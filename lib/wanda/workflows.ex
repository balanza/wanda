defmodule Wanda.Workflows do
  @moduledoc """
  Workflows context — persistence layer for workflow executions and action invocations.
  """

  import Ecto.Query

  alias Wanda.Repo

  alias Wanda.Workflows.{
    ActionInvocation,
    WorkflowExecution
  }

  @doc """
  Create a new workflow execution with status "pending".
  """
  @spec create_workflow_execution!(String.t(), String.t(), map()) :: WorkflowExecution.t()
  def create_workflow_execution!(id, script, arguments) do
    %WorkflowExecution{}
    |> WorkflowExecution.changeset(%{
      id: id,
      status: "pending",
      script: script,
      arguments: arguments
    })
    |> Repo.insert!()
  end

  @doc """
  Fetch a workflow execution by ID, preloading action_invocations ordered by action_index.
  """
  @spec get_workflow_execution!(String.t()) :: WorkflowExecution.t()
  def get_workflow_execution!(id) do
    invocations_query = from(ai in ActionInvocation, order_by: [asc: ai.action_index])

    WorkflowExecution
    |> Repo.get!(id)
    |> Repo.preload(action_invocations: invocations_query)
  end

  @doc """
  Update the status of a workflow execution.
  """
  @spec update_workflow_status!(String.t(), String.t()) :: WorkflowExecution.t()
  def update_workflow_status!(id, status) do
    WorkflowExecution
    |> Repo.get!(id)
    |> WorkflowExecution.changeset(%{status: status})
    |> Repo.update!()
  end

  @doc """
  Mark a workflow execution as completed with the given result.
  """
  @spec complete_workflow_execution!(String.t(), any()) :: WorkflowExecution.t()
  def complete_workflow_execution!(id, result) do
    WorkflowExecution
    |> Repo.get!(id)
    |> WorkflowExecution.changeset(%{status: "completed", result: wrap_result(result)})
    |> Repo.update!()
  end

  @doc """
  Mark a workflow execution as failed with the given reason.
  """
  @spec fail_workflow_execution!(String.t(), String.t()) :: WorkflowExecution.t()
  def fail_workflow_execution!(id, reason) do
    WorkflowExecution
    |> Repo.get!(id)
    |> WorkflowExecution.changeset(%{status: "failed", result: %{"error" => reason}})
    |> Repo.update!()
  end

  @doc """
  Create a new action invocation record with nil result.
  """
  @spec create_action_invocation!(String.t(), integer(), String.t(), list()) ::
          ActionInvocation.t()
  def create_action_invocation!(execution_id, action_index, action_type, args) do
    %ActionInvocation{}
    |> ActionInvocation.changeset(%{
      workflow_execution_id: execution_id,
      action_index: action_index,
      action_type: action_type,
      args: Enum.map(args, &stringify_arg/1)
    })
    |> Repo.insert!()
  end

  @doc """
  Set the result of an action invocation.
  """
  @spec set_action_invocation_result!(integer(), any()) :: ActionInvocation.t()
  def set_action_invocation_result!(invocation_id, result) do
    ActionInvocation
    |> Repo.get!(invocation_id)
    |> ActionInvocation.changeset(%{result: wrap_result(result)})
    |> Repo.update!()
  end

  @doc """
  Get the pending action invocation (nil result) for a workflow execution.
  """
  @spec get_pending_action_invocation(String.t()) :: ActionInvocation.t() | nil
  def get_pending_action_invocation(execution_id) do
    from(ai in ActionInvocation,
      where: ai.workflow_execution_id == ^execution_id and is_nil(ai.result),
      order_by: [asc: ai.action_index],
      limit: 1
    )
    |> Repo.one()
  end

  @doc """
  Get an action invocation by execution_id and action_index.
  """
  @spec get_action_invocation_by_index(String.t(), integer()) :: ActionInvocation.t() | nil
  def get_action_invocation_by_index(execution_id, action_index) do
    from(ai in ActionInvocation,
      where: ai.workflow_execution_id == ^execution_id and ai.action_index == ^action_index
    )
    |> Repo.one()
  end

  # Wraps non-map results into a map for JSONB storage
  defp wrap_result(result) when is_map(result), do: result
  defp wrap_result(result), do: %{"value" => result}

  defp stringify_arg(arg) when is_binary(arg), do: arg
  defp stringify_arg(nil), do: ""
  defp stringify_arg(arg), do: Jason.encode!(arg)
end
