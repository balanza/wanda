defmodule Wanda.Workflows.Server do
  @moduledoc """
  GenServer that orchestrates a single workflow execution.

  One GenServer per running workflow, started under `Wanda.Workflows.Supervisor`.
  The workflow RHAI script is re-evaluated repeatedly; on each run, previous action
  results are replayed until the script either completes or hits a new action.
  """

  use GenServer, restart: :temporary

  alias Wanda.Workflows
  alias Wanda.Workflows.{Actions, Engine}

  require Logger

  @action_timeout :timer.seconds(30)

  defmodule State do
    @moduledoc false
    defstruct [
      :workflow_execution_id,
      :script,
      :arguments,
      :timer_ref
    ]
  end

  ## Public API

  @doc """
  Start a new workflow execution.
  """
  def start_workflow(id, script, arguments) do
    {:ok, _pid} =
      DynamicSupervisor.start_child(
        Wanda.Workflows.Supervisor,
        {__MODULE__, workflow_execution_id: id, script: script, arguments: arguments}
      )

    :ok
  end

  @doc """
  Push an action result to a running workflow.
  """
  def receive_action_result(workflow_execution_id, action_index, result) do
    workflow_execution_id
    |> via_tuple()
    |> GenServer.cast({:receive_action_result, action_index, result})
  end

  ## GenServer callbacks

  def start_link(opts) do
    workflow_execution_id = Keyword.fetch!(opts, :workflow_execution_id)

    GenServer.start_link(
      __MODULE__,
      %State{
        workflow_execution_id: workflow_execution_id,
        script: Keyword.fetch!(opts, :script),
        arguments: Keyword.fetch!(opts, :arguments)
      },
      name: via_tuple(workflow_execution_id)
    )
  end

  @impl true
  def init(%State{workflow_execution_id: id, script: script, arguments: arguments} = state) do
    Logger.debug("Starting workflow execution: #{id}")

    Workflows.create_workflow_execution!(id, script, arguments)
    Workflows.update_workflow_status!(id, "running")

    {:ok, state, {:continue, :run_workflow}}
  end

  @impl true
  def handle_continue(
        :run_workflow,
        %State{
          workflow_execution_id: id,
          script: script,
          arguments: arguments
        } = state
      ) do
    execution = Workflows.get_workflow_execution!(id)

    case Engine.run(script, arguments, execution.action_invocations) do
      {:completed, result} ->
        Logger.debug("Workflow #{id} completed with result: #{inspect(result)}")
        Workflows.complete_workflow_execution!(id, result)
        {:stop, :normal, state}

      {:interrupted, %{action_index: action_index, action_type: action_type, args: args}} ->
        Logger.debug(
          "Workflow #{id} interrupted at action #{action_index} of type #{action_type}: #{inspect(args)}"
        )

        Workflows.create_action_invocation!(id, action_index, action_type, args)
        trigger_action(action_type, id, action_index, args)
        timer_ref = schedule_timeout(action_type, action_index)
        {:noreply, %State{state | timer_ref: timer_ref}}

      {:error, reason} ->
        Logger.error("Workflow #{id} failed: #{reason}")
        Workflows.fail_workflow_execution!(id, reason)
        {:stop, :normal, state}
    end
  end

  @impl true
  def handle_cast(
        {:receive_action_result, action_index, result},
        %State{workflow_execution_id: id} = state
      ) do
    Logger.debug("Workflow #{id} received result for action #{action_index}")

    case Workflows.get_action_invocation_by_index(id, action_index) do
      nil ->
        Logger.error(
          "No action invocation found for workflow #{id}, action_index #{action_index}"
        )

        {:noreply, state}

      invocation ->
        cancel_timeout(state.timer_ref)
        Workflows.set_action_invocation_result!(invocation.id, result)
        {:noreply, %State{state | timer_ref: nil}, {:continue, :run_workflow}}
    end
  end

  @impl true
  def handle_info(
        {:action_timeout, action_index},
        %State{workflow_execution_id: id} = state
      ) do
    Logger.error("Workflow #{id} timed out waiting for action #{action_index}")
    Workflows.fail_workflow_execution!(id, "action #{action_index} timed out")
    {:stop, :normal, %State{state | timer_ref: nil}}
  end

  @impl true
  def handle_info({:sleep_completed, action_index}, %State{workflow_execution_id: id} = state) do
    Logger.debug("Workflow #{id} sleep completed for action #{action_index}")
    receive_action_result(id, action_index, "")
    {:noreply, state}
  end

  defp trigger_action("gatherer", id, action_index, [host_id, name, arg]),
    do: Actions.gatherer(id, action_index, host_id, name, arg)

  defp trigger_action("operator", id, action_index, [host_id, name, arg]),
    do: Actions.operator(id, action_index, host_id, name, arg)

  defp trigger_action("sleep", _id, action_index, [duration_ms | _]) do
    ms = parse_duration(duration_ms)
    Process.send_after(self(), {:sleep_completed, action_index}, ms)
  end

  defp schedule_timeout(action_type, action_index) when action_type in ["gatherer", "operator"],
    do: Process.send_after(self(), {:action_timeout, action_index}, @action_timeout)

  defp schedule_timeout(_action_type, _action_index), do: nil

  defp cancel_timeout(nil), do: :ok
  defp cancel_timeout(ref), do: Process.cancel_timer(ref)

  defp parse_duration(ms) when is_integer(ms), do: ms
  defp parse_duration(ms) when is_binary(ms), do: String.to_integer(ms)

  defp via_tuple(workflow_execution_id),
    do: {:via, :global, {__MODULE__, workflow_execution_id}}
end
