defmodule WandaWeb.V1.WorkflowControllerTest do
  use WandaWeb.ConnCase

  import Mox

  alias Wanda.Workflows

  setup :set_mox_global
  setup :verify_on_exit!

  describe "POST /api/v1/workflows" do
    test "starts a new workflow execution", %{conn: conn} do
      conn =
        post(conn, "/api/v1/workflows", %{
          "script_id" => "simple_add",
          "arguments" => []
        })

      assert %{"id" => id, "status" => "running"} = json_response(conn, 201)
      assert is_binary(id)

      # Give it time to complete
      Process.sleep(100)

      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "completed"
    end

    test "returns not found for unknown script_id", %{conn: conn} do
      conn =
        post(conn, "/api/v1/workflows", %{
          "script_id" => "nonexistent_script",
          "arguments" => []
        })

      assert %{"error" => _} = json_response(conn, 404)
    end
  end

  describe "GET /api/v1/workflows/:id" do
    test "returns workflow execution details", %{conn: conn} do
      expect(Wanda.Workflows.Actions.Mock, :gatherer, fn _, 1, "h1", "foo@v1", "arg" -> :ok end)

      post_conn =
        post(conn, "/api/v1/workflows", %{
          "script_id" => "single_call",
          "arguments" => ["h1"]
        })

      %{"id" => id} = json_response(post_conn, 201)
      Process.sleep(100)

      conn = get(conn, "/api/v1/workflows/#{id}")

      assert %{
               "id" => ^id,
               "status" => "running",
               "action_invocations" => [
                 %{
                   "action_index" => 1,
                   "action_type" => "gatherer",
                   "args" => ["h1", "foo@v1", "arg"],
                   "result" => nil
                 }
               ]
             } = json_response(conn, 200)
    end
  end

  describe "POST /api/v1/workflows/:id/action_results" do
    test "pushes an action result and workflow continues", %{conn: conn} do
      expect(Wanda.Workflows.Actions.Mock, :gatherer, fn _, 1, "h1", "foo@v1", "arg" -> :ok end)

      post_conn =
        post(conn, "/api/v1/workflows", %{
          "script_id" => "single_call",
          "arguments" => ["h1"]
        })

      %{"id" => id} = json_response(post_conn, 201)
      Process.sleep(100)

      conn =
        post(conn, "/api/v1/workflows/#{id}/action_results", %{
          "action_index" => 1,
          "result" => "gathered_value"
        })

      assert %{"status" => "ok"} = json_response(conn, 200)
      Process.sleep(100)

      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "completed"
      assert execution.result == %{"value" => "gathered_value"}
    end
  end
end
