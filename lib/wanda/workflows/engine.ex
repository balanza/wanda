defmodule Wanda.Workflows.Engine do
  @moduledoc """
  Core module that evaluates a workflow RHAI script against a set of
  previously-resolved action invocations.

  Returns either a completed result or an interrupt requesting a new agent action.
  """

  alias Wanda.EvaluationEngine
  alias Wanda.Workflows.ActionInvocation

  @type run_result ::
          {:completed, any()}
          | {:interrupted, map()}
          | {:error, String.t()}

  @doc """
  Evaluate a workflow RHAI script.

  The script must declare a `fn workflow(...)` function. The engine prepends the
  `action` closure preamble, appends a `workflow(engine, arg1, arg2, ...)` invocation
  using the provided arguments, and evaluates.

  Returns:
  - `{:completed, result}` if the script finishes normally
  - `{:interrupted, %{action_index: integer, args: list}}` if an `action` has no cached result
  - `{:error, message}` on script errors
  """
  @spec run(String.t(), list(), [ActionInvocation.t()]) :: run_result()
  def run(script, arguments, action_invocations) do
    engine = EvaluationEngine.new()

    invocations_map = build_invocations_map(action_invocations)

    scope = %{"__invocations" => invocations_map}

    full_script = build_full_script(script, arguments)

    # IO.puts("Full script:")
    # full_script
    # |> String.split("\n")
    # |> Enum.with_index(1)
    # |> Enum.each(fn {line, idx} -> IO.puts("#{idx}: #{line}") end)

    case EvaluationEngine.eval(engine, full_script, scope) do
      {:ok, result} ->
        {:completed, result}

      {:error, {_error_type, message}} ->
        handle_error(message)

      {:error, error} ->
        {:error, inspect(error)}
    end
  end

  defp build_full_script(script, arguments) do
    args =
      arguments
      |> Enum.map(&Jason.encode!/1)
      |> Enum.join(", ")

    extra_args = if args == "", do: "", else: ", #{args}"

    """
    #{script};

    let __idx = 0;

    let action = |action_type, args| {
      __idx += 1;
      let key = `${__idx}`;
      if !__invocations.keys().contains(key) {
        let payload = \#{ idx: __idx, action_type: action_type, args: args };
        throw `INTERRUPT::${payload.to_json()}`;
      }

      let result = __invocations[key];

      if type_of(result) == "map" && result.contains("error") {
        throw result;
      }

      result
    };

    let gatherer = |host_id, name, arg| {
      action.call("gatherer", [host_id, name, arg])
    };

    let operator = |host_id, name, arg| {
      action.call("operator", [host_id, name, arg])
    };

    let sleep = |duration_ms| {
      action.call("sleep", [duration_ms, (), ()])
    };

    let retry = |max_retries, interval, lambda, args| {
      let attempt = 0;

      while (attempt < max_retries) {
        try {
          if args.len() == 0 {
            return lambda.call();
          } else if args.len() == 1 {
            return lambda.call(args[0]);
          } else if args.len() == 2 {
            return lambda.call(args[0], args[1]);
          } else if args.len() == 3 {
            return lambda.call(args[0], args[1], args[2]);
          } else if args.len() == 4 {
            return lambda.call(args[0], args[1], args[2], args[3]);
          } else {
            throw `retry action supports up to 4 arguments, got ${args.len()}`;
          }
        } catch (err) {

          if (type_of(err) == "string" && err.starts_with("INTERRUPT::")) {
            throw err;
          }

          if (attempt == max_retries - 1) {
            throw err;
          }
          attempt += 1;

          sleep.call(interval);
        }
      }
    };

    let engine = \#{action: action, gatherer: gatherer, operator: operator, sleep: sleep, retry: retry};

    workflow(engine#{extra_args})
    """
  end

  defp build_invocations_map(action_invocations) do
    action_invocations
    |> Enum.filter(fn %ActionInvocation{result: result} -> result != nil end)
    |> Map.new(fn %ActionInvocation{action_index: index, result: result} ->
      {to_string(index), unwrap_result(result)}
    end)
  end

  # Unwrap values that were wrapped for JSONB storage
  defp unwrap_result(%{"value" => value}), do: stringify_keys(value)
  defp unwrap_result(result), do: stringify_keys(result)

  defp stringify_keys(%{} = map) do
    Map.new(map, fn {k, v} -> {to_string(k), stringify_keys(v)} end)
  end

  defp stringify_keys(other), do: other

  defp handle_error(message) when is_binary(message) do
    case parse_exception(message) do
      {:ok, interrupt_info} ->
        {:interrupted, interrupt_info}

      :not_interrupt ->
        {:error, message}
    end
  end

  defp parse_exception(message) do
    # RHAI wraps errors with a call stack; extract the first line and strip prefixes
    cleaned =
      message
      |> String.split("\n")
      |> List.first()
      |> String.replace(~r/^Runtime error:\s+/, "")
      |> String.replace(~r/\s+\(line \d+, position \d+\)\z/, "")

    case String.split(cleaned, "::", parts: 2) do
      ["INTERRUPT", json_payload] ->
        case Jason.decode(json_payload) do
          {:ok, %{"idx" => idx, "action_type" => action_type, "args" => args}} ->
            {:ok,
             %{
               action_index: idx,
               action_type: action_type,
               args: args
             }}

          _ ->
            :not_interrupt
        end

      _ ->
        :not_interrupt
    end
  end
end
