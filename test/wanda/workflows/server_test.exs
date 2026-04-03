defmodule Wanda.Workflows.ServerTest do
  use Wanda.DataCase

  import Mox

  alias Wanda.Workflows
  alias Wanda.Workflows.Server

  setup :set_mox_global
  setup :verify_on_exit!

  describe "workflow execution lifecycle" do
    test "simple workflow with no actions completes immediately" do
      id = UUID.uuid4()
      script = "fn workflow(engine) { let x = 42; x }"

      assert :ok = Server.start_workflow(id, script, [])

      # Give the GenServer time to complete
      Process.sleep(100)

      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "completed"
      assert execution.result == %{"value" => 42}
      assert execution.action_invocations == []
    end

    test "workflow with one action: interrupts, receives result, completes" do
      id = UUID.uuid4()

      script = """
      fn workflow(engine) {
        let status = engine.gatherer.call("host1", "saptune@v1", "status");
        status
      }
      """

      expect(Wanda.Workflows.Actions.Mock, :gatherer, fn ^id,
                                                         1,
                                                         "host1",
                                                         "saptune@v1",
                                                         "status" ->
        :ok
      end)

      assert :ok = Server.start_workflow(id, script, [])

      # Wait for first evaluation (interrupt)
      Process.sleep(100)

      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "running"
      assert length(execution.action_invocations) == 1

      [invocation] = execution.action_invocations
      assert invocation.action_index == 1
      assert invocation.action_type == "gatherer"
      assert invocation.args == ["host1", "saptune@v1", "status"]
      assert invocation.result == nil

      expect(Wanda.Workflows.Actions.Mock, :gatherer, 0, fn _, _, _, _, _ -> :ok end)

      # Push the result
      Server.receive_action_result(id, 1, "ok")

      # Wait for re-evaluation
      Process.sleep(100)

      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "completed"
      assert execution.result == %{"value" => "ok"}
    end

    test "workflow with two actions: full loop" do
      id = UUID.uuid4()

      script = """
      fn workflow(engine) {
        let a = engine.gatherer.call("h1", "foo@v1", "arg1");
        let b = engine.operator.call("h1", "bar@v1", "arg2");
        b
      }
      """

      expect(Wanda.Workflows.Actions.Mock, :gatherer, fn ^id, 1, "h1", "foo@v1", "arg1" -> :ok end)

      assert :ok = Server.start_workflow(id, script, [])
      Process.sleep(100)

      # First interrupt
      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "running"
      assert length(execution.action_invocations) == 1

      expect(Wanda.Workflows.Actions.Mock, :operator, fn ^id, 2, "h1", "bar@v1", "arg2" -> :ok end)

      Server.receive_action_result(id, 1, "first_done")
      Process.sleep(100)

      # Second interrupt
      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "running"
      assert length(execution.action_invocations) == 2

      Server.receive_action_result(id, 2, "second_done")
      Process.sleep(100)

      # Completed
      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "completed"
      assert execution.result == %{"value" => "second_done"}
    end

    test "workflow with script error marks execution as failed" do
      id = UUID.uuid4()
      script = "fn workflow(engine) { let x = undefined_var; }"

      assert :ok = Server.start_workflow(id, script, [])
      Process.sleep(100)

      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "failed"
      assert %{"error" => _} = execution.result
    end

    test "workflow with sleep action waits and resumes automatically" do
      id = UUID.uuid4()

      script = """
      fn workflow(engine) {
        let a = engine.gatherer.call("h1", "check@v1", "status");
        engine.sleep.call(200);
        let b = engine.gatherer.call("h1", "check@v1", "status");
        b
      }
      """

      expect(Wanda.Workflows.Actions.Mock, :gatherer, fn ^id, 1, "h1", "check@v1", "status" ->
        :ok
      end)

      assert :ok = Server.start_workflow(id, script, [])
      Process.sleep(100)

      # First action interrupts
      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "running"
      assert length(execution.action_invocations) == 1

      # Push first gatherer result — should then hit the sleep action
      Server.receive_action_result(id, 1, "ok")
      Process.sleep(50)

      # Sleep action should have been recorded, but timer hasn't fired yet
      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "running"
      assert length(execution.action_invocations) == 2

      sleep_invocation = Enum.find(execution.action_invocations, &(&1.action_index == 2))
      assert sleep_invocation.action_type == "sleep"

      # After sleep timer fires the server resumes and hits the third action
      expect(Wanda.Workflows.Actions.Mock, :gatherer, fn ^id, 3, "h1", "check@v1", "status" ->
        :ok
      end)

      Process.sleep(300)

      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "running"
      assert length(execution.action_invocations) == 3

      # Complete the third action
      Server.receive_action_result(id, 3, "final")
      Process.sleep(100)

      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "completed"
      assert execution.result == %{"value" => "final"}
    end

    test "workflow with branching based on action results" do
      id = UUID.uuid4()

      script = """
      fn workflow(engine) {
        let status = engine.gatherer.call("h1", "check@v1", "status");
        if status == "fail" {
          "skipped"
        } else {
          engine.operator.call("h1", "fix@v1", "apply")
        }
      }
      """

      expect(Wanda.Workflows.Actions.Mock, :gatherer, fn ^id, 1, "h1", "check@v1", "status" ->
        :ok
      end)

      assert :ok = Server.start_workflow(id, script, [])
      Process.sleep(100)

      # First action interrupts — push "fail" so the else branch is not taken
      Server.receive_action_result(id, 1, "fail")
      Process.sleep(100)

      # Should complete with "skipped" — no second action
      execution = Workflows.get_workflow_execution!(id)
      assert execution.status == "completed"
      assert execution.result == %{"value" => "skipped"}
      assert length(execution.action_invocations) == 1
    end
  end
end
