defmodule WandaWeb.V1.WorkflowController do
  use WandaWeb, :controller

  alias Wanda.Workflows
  alias Wanda.Workflows.Server

  def create(conn, %{"script_id" => script_id} = params) do
    id = UUID.uuid4()
    arguments = Map.get(params, "arguments") || []

    case load_script(script_id) do
      {:ok, script} ->
        :ok = Server.start_workflow(id, script, arguments)

        conn
        |> put_status(:created)
        |> json(%{id: id, status: "running"})

      {:error, :not_found} ->
        conn
        |> put_status(:not_found)
        |> json(%{error: "Workflow script '#{script_id}' not found"})
    end
  end

  def show(conn, %{"id" => id}) do
    execution = Workflows.get_workflow_execution!(id)

    conn
    |> put_status(:ok)
    |> json(%{
      id: execution.id,
      status: execution.status,
      script: execution.script,
      arguments: execution.arguments,
      result: execution.result,
      action_invocations:
        Enum.map(execution.action_invocations, fn ai ->
          %{
            action_index: ai.action_index,
            action_type: ai.action_type,
            args: ai.args,
            result: ai.result
          }
        end)
    })
  end

  def action_results(conn, %{"id" => id, "action_index" => action_index, "result" => result}) do
    Server.receive_action_result(id, action_index, result)

    conn
    |> put_status(:ok)
    |> json(%{status: "ok"})
  end

  defp load_script(script_id) do
    workflows_dir = Application.fetch_env!(:wanda, :workflows_dir)
    path = Path.join(workflows_dir, "#{script_id}.rhai")

    case File.read(path) do
      {:ok, content} -> {:ok, content}
      {:error, _} -> {:error, :not_found}
    end
  end
end
