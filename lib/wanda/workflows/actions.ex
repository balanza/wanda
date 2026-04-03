defmodule Wanda.Workflows.Actions do
  @moduledoc """
  Behaviour for triggering workflow actions on agents.

  Implementations are responsible for dispatching the request to the appropriate
  agent and returning `:ok`. The workflow execution ID and action index are passed
  so the agent can report the result back via `push_action_result`.
  """

  @callback gatherer(
              workflow_execution_id :: String.t(),
              action_index :: integer(),
              host_id :: String.t(),
              name :: String.t(),
              arg :: String.t()
            ) :: :ok

  @callback operator(
              workflow_execution_id :: String.t(),
              action_index :: integer(),
              host_id :: String.t(),
              name :: String.t(),
              arg :: String.t()
            ) :: :ok

  def gatherer(workflow_execution_id, action_index, host_id, name, arg),
    do: impl().gatherer(workflow_execution_id, action_index, host_id, name, arg)

  def operator(workflow_execution_id, action_index, host_id, name, arg),
    do: impl().operator(workflow_execution_id, action_index, host_id, name, arg)

  defp impl, do: Application.fetch_env!(:wanda, __MODULE__)
end
