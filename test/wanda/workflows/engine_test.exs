defmodule Wanda.Workflows.EngineTest do
  use ExUnit.Case, async: true

  alias Wanda.Workflows.Engine
  alias Wanda.Workflows.ActionInvocation

  defp build_invocation(action_index, result) do
    %ActionInvocation{
      id: action_index,
      action_index: action_index,
      action_type: "gatherer",
      args: [],
      result: result,
      workflow_execution_id: "test"
    }
  end

  describe "run/3" do
    test "script with no actions returns completed result" do
      script = "fn workflow(engine) { let x = 1 + 2; x }"

      assert {:completed, 3} = Engine.run(script, [], [])
    end

    test "script with one action and no invocations returns interrupted" do
      script = """
      fn workflow(engine) {
        let status = engine.action.call("gatherer", ["host1", "saptune@v1", "status"]);
        status
      }
      """

      assert {:interrupted,
              %{
                action_index: 1,
                action_type: "gatherer",
                args: ["host1", "saptune@v1", "status"]
              }} = Engine.run(script, [], [])
    end

    test "script with one action and matching invocation returns completed" do
      script = """
      fn workflow(engine) {
        let status = engine.action.call("gatherer", ["host1", "saptune@v1", "status"]);
        status
      }
      """

      invocations = [build_invocation(1, "ok")]

      assert {:completed, "ok"} = Engine.run(script, [], invocations)
    end

    test "script with two actions, first resolved, second interrupts" do
      script = """
      fn workflow(engine) {
        let a = engine.action.call("gatherer", ["h1", "foo@v1", "arg1"]);
        let b = engine.action.call("operator", ["h1", "bar@v1", "arg2"]);
        b
      }
      """

      invocations = [build_invocation(1, "first_result")]

      assert {:interrupted,
              %{
                action_index: 2,
                action_type: "operator",
                args: ["h1", "bar@v1", "arg2"]
              }} = Engine.run(script, [], invocations)
    end

    test "script with two actions, both resolved, returns completed" do
      script = """
      fn workflow(engine) {
        let a = engine.action.call("gatherer", ["h1", "foo@v1", "arg1"]);
        let b = engine.action.call("operator", ["h1", "bar@v1", "arg2"]);
        b
      }
      """

      invocations = [
        build_invocation(1, "first_result"),
        build_invocation(2, "second_result")
      ]

      assert {:completed, "second_result"} = Engine.run(script, [], invocations)
    end

    test "script with branching - ok path triggers second action" do
      script = """
      fn workflow(engine) {
        let status = engine.action.call("gatherer", ["h1", "check@v1", "status"]);
        if status == "ok" {
          engine.action.call("operator", ["h1", "fix@v1", "arg"])
        } else {
          "skipped"
        }
      }
      """

      invocations = [build_invocation(1, "ok")]

      assert {:interrupted,
              %{
                action_index: 2,
                action_type: "operator",
                args: ["h1", "fix@v1", "arg"]
              }} = Engine.run(script, [], invocations)
    end

    test "script with branching - fail path completes immediately" do
      script = """
      fn workflow(engine) {
        let status = engine.action.call("gatherer", ["h1", "check@v1", "status"]);
        if status == "ok" {
          engine.action.call("operator", ["h1", "fix@v1", "arg"])
        } else {
          "skipped"
        }
      }
      """

      invocations = [build_invocation(1, "fail")]

      assert {:completed, "skipped"} = Engine.run(script, [], invocations)
    end

    test "script with arguments in scope" do
      script = """
      fn workflow(engine, host_id) {
        let status = engine.action.call("gatherer", [host_id, "saptune@v1", "status"]);
        status
      }
      """

      invocations = [build_invocation(1, "result_from_host")]

      assert {:completed, "result_from_host"} =
               Engine.run(script, ["agent-abc123"], invocations)
    end

    test "script error returns error tuple" do
      script = "fn workflow(engine) { let x = undefined_var; }"

      assert {:error, message} = Engine.run(script, [], [])
      assert is_binary(message)
    end

    test "script with one action retried and completed" do
      script = """
      fn workflow(engine) {
        let status = engine.retry.call(
          3,
          1000,
          engine.gatherer,
          ["host1", "saptune@v1", "status"]
        );
        status
      }
      """

      invocations = [
        build_invocation(1, %{error: "some error"}),
        # sleep
        build_invocation(2, ""),
        build_invocation(3, %{error: "some error"}),
        # sleep
        build_invocation(4, ""),
        build_invocation(5, "ok")
      ]

      assert {:completed, "ok"} = Engine.run(script, [], invocations)
    end

    test "script with one action retried and failed" do
      script = """
      fn workflow(engine) {
        let status = engine.retry.call(
          3,
          1000,
          engine.gatherer,
          ["host1", "saptune@v1", "status"]
        );
        status
      }
      """

      invocations = [
        build_invocation(1, %{error: "some error"}),
        # sleep
        build_invocation(2, ""),
        build_invocation(3, %{error: "some error"}),
        # sleep
        build_invocation(4, ""),
        build_invocation(5, %{error: "final error"})
      ]

      assert {:error, _} = Engine.run(script, [], invocations)
    end
  end
end
