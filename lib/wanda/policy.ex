defmodule Wanda.Policy do
  @moduledoc """
  Handles integration events.
  """

  alias Trento.Checks.V1.{
    ExecutionRequested,
    FactsGathered
  }

  alias Trento.Operations.V1.{
    OperationRequested,
    OperatorExecutionCompleted
  }

  alias Wanda.Messaging.Mapper

  alias Wanda.Operations.Catalog.Registry

  require Logger

  @spec handle_event(
          ExecutionRequested.t()
          | FactsGathered.t()
          | OperationRequested.t()
          | OperatorExecutionCompleted.t()
        ) :: :ok | {:error, any}
  def handle_event(event) do
    Logger.debug("Handling event #{inspect(event)}")

    handle(event)
  end

  defp handle(%ExecutionRequested{} = message) do
    %{
      execution_id: execution_id,
      group_id: group_id,
      targets: targets,
      env: env,
      target_type: target_type
    } = Mapper.from_execution_requested(message)

    execution_server_impl().start_execution(
      execution_id,
      group_id,
      targets,
      target_type,
      env
    )
  end

  defp handle(%FactsGathered{group_id: "workflow:" <> _ = group_id} = message) do
    IO.inspect(message, label: "Handling FactsGathered for workflow")
    %{facts_gathered: facts_gathered} = Mapper.from_facts_gathererd(message)

    [_prefix, workflow_execution_id, action_index_str] = String.split(group_id, ":")
    action_index = String.to_integer(action_index_str)

    result = extract_workflow_fact_result(facts_gathered)

    Wanda.Workflows.Server.receive_action_result(workflow_execution_id, action_index, result)
  end

  defp handle(%FactsGathered{} = message) do
    %{
      execution_id: execution_id,
      group_id: group_id,
      agent_id: agent_id,
      facts_gathered: facts_gathered
    } = Mapper.from_facts_gathererd(message)

    execution_server_impl().receive_facts(
      execution_id,
      group_id,
      agent_id,
      facts_gathered
    )
  end

  defp handle(%OperationRequested{} = message) do
    %{
      operation_id: operation_id,
      group_id: group_id,
      operation_type: operation_type,
      targets: targets
    } = Mapper.from_operation_requested(message)

    with {:ok, operation} <- Registry.get_operation(operation_type),
         :ok <-
           operation_server_impl().start_operation(
             operation_id,
             group_id,
             operation,
             targets
           ) do
      :ok
    else
      {:error, error} ->
        Logger.error("Invalid operation request: #{error}")

        {:error, error}
    end
  end

  defp handle(%OperatorExecutionCompleted{group_id: "workflow:" <> _ = group_id} = message) do
    %{operator_result: operator_result} = Mapper.from_operator_execution_completed(message)

    [_prefix, workflow_execution_id, action_index_str] = String.split(group_id, ":")
    action_index = String.to_integer(action_index_str)

    result = extract_workflow_operator_result(operator_result)

    Wanda.Workflows.Server.receive_action_result(workflow_execution_id, action_index, result)
  end

  defp handle(%OperatorExecutionCompleted{} = message) do
    %{
      operation_id: operation_id,
      group_id: group_id,
      step_number: step_number,
      agent_id: agent_id,
      operator_result: operator_result
    } = Mapper.from_operator_execution_completed(message)

    operation_server_impl().receive_operation_reports(
      operation_id,
      group_id,
      step_number,
      agent_id,
      operator_result
    )
  end

  defp extract_workflow_operator_result(%Wanda.Operations.OperatorResult{
         phase: phase,
         diff: diff
       }) do
    %{"phase" => to_string(phase), "diff" => diff}
  end

  defp extract_workflow_operator_result(%Wanda.Operations.OperatorError{
         phase: phase,
         message: message
       }) do
    %{"error" => message, "phase" => to_string(phase)}
  end

  defp extract_workflow_fact_result(facts_gathered) do
    IO.inspect(facts_gathered, label: "Extracting workflow fact result")

    case facts_gathered do
      [%Wanda.Executions.Fact{value: value}] -> value
      [%Wanda.Executions.FactError{message: message}] -> %{"error" => message}
      _ -> %{"error" => "unexpected gatherer response"}
    end
  end

  defp execution_server_impl,
    do: Application.fetch_env!(:wanda, Wanda.Policy)[:execution_server_impl]

  defp operation_server_impl,
    do: Application.fetch_env!(:wanda, Wanda.Policy)[:operation_server_impl]
end
