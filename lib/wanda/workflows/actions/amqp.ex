defmodule Wanda.Workflows.Actions.AMQP do
  @moduledoc """
  AMQP-based implementation of the `Wanda.Workflows.Actions` behaviour.

  Dispatches `FactsGatheringRequested` messages to agents via the existing
  checks AMQP publisher. The `group_id` is set to `"workflow:<id>:<index>"`
  so that `Wanda.Policy` can route the response back to the workflow server.
  """

  @behaviour Wanda.Workflows.Actions

  alias Wanda.Messaging

  alias Trento.Checks.V1.{
    FactRequest,
    FactsGatheringRequested,
    FactsGatheringRequestedTarget
  }

  alias Wanda.Messaging.Mapper

  @impl true
  def gatherer(workflow_execution_id, action_index, host_id, name, arg) do
    group_id = "workflow:#{workflow_execution_id}:#{action_index}"

    message = %FactsGatheringRequested{
      execution_id: workflow_execution_id,
      group_id: group_id,
      targets: [
        %FactsGatheringRequestedTarget{
          agent_id: host_id,
          fact_requests: [
            %FactRequest{
              check_id: "workflow_action_#{action_index}",
              name: "result",
              gatherer: name,
              argument: arg
            }
          ]
        }
      ]
    }

    IO.inspect(message, label: "Publishing FactsGatheringRequested")

    Messaging.publish(Wanda.Executions.Messaging.Publisher, "agents", message)
  end

  @impl true
  def operator(workflow_execution_id, action_index, host_id, name, arg) do
    group_id = "workflow:#{workflow_execution_id}:#{action_index}"

    arguments = if is_map(arg), do: arg, else: %{"arg" => arg}
    targets = [%{agent_id: host_id, arguments: arguments}]

    message =
      Mapper.to_operator_execution_requested(
        workflow_execution_id,
        group_id,
        action_index,
        name,
        targets
      )

    Messaging.publish(Wanda.Operations.Messaging.Publisher, "agents", message)
  end
end
