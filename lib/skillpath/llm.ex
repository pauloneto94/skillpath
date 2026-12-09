defmodule Skillpath.LLM do
  @moduledoc """
  The contract between the app and a language model.

  A request asks for one JSON object that matches a schema. An adapter
  answers with the decoded object, or with an error from a small fixed
  set, so callers can always fall back to a graph-based result:

    * `Skillpath.LLM.Anthropic` — the Claude Messages API, over Req
    * `Skillpath.LLM.Fake` — for tests, never touches the network

  The adapter comes from `config :skillpath, :llm_adapter`, or the
  `:adapter` option.

  Every call goes through `Skillpath.LLM.Guard` (the `:guard` option, or
  `config :skillpath, :llm_guard`; `nil` turns it off): a circuit
  breaker that stops calling a service that keeps failing, plus fault
  injection for demos. Setting `LLM_SIMULATE_FAILURE` to `timeout`,
  `http_500`, `rate_limit` or `bad_json` starts with that fault on.
  """

  alias Skillpath.LLM.Guard

  require Logger

  @type request :: %{
          required(:system) => String.t(),
          required(:prompt) => String.t(),
          required(:schema) => map(),
          optional(:max_tokens) => pos_integer(),
          optional(:timeout_ms) => pos_integer()
        }

  @type error ::
          :not_configured
          | :timeout
          | :rate_limited
          | :unavailable
          | {:http_error, pos_integer()}
          | :network
          | :refusal
          | :truncated
          | :empty_response
          | :invalid_json
          | :crashed
          | :circuit_open

  @event [:skillpath, :llm, :call]

  @callback complete(request(), keyword()) :: {:ok, map()} | {:error, error()}

  @doc """
  Sends `request` to the configured adapter. Never raises: an exception
  in the adapter becomes `{:error, :crashed}`.

  Options: `:adapter`, `:guard`, and `:label` (how the call shows in the
  guard's log); the rest go to the adapter.

  Every call is a `:telemetry` span, `[:skillpath, :llm, :call]`. The
  `:stop` event carries the duration and, in its metadata, the `label`,
  the `outcome` (`:ok` or `:error`) and a `reason` with few values
  (`:timeout`, `:circuit_open`, `:http_error`...), so it can be a metric
  tag. `SkillpathWeb.Telemetry` turns it into LiveDashboard metrics.
  """
  @spec complete(request(), keyword()) :: {:ok, map()} | {:error, error()}
  def complete(request, opts \\ []) do
    {adapter, opts} = Keyword.pop_lazy(opts, :adapter, &adapter/0)
    {guard, opts} = Keyword.pop_lazy(opts, :guard, &guard/0)
    {label, opts} = Keyword.pop(opts, :label, "Agent call")

    :telemetry.span(@event, %{label: label}, fn ->
      result = guarded(guard, label, &run(&1, adapter, request, opts))
      {result, Map.merge(%{label: label}, outcome(result))}
    end)
  end

  defp run(nil, adapter, request, opts), do: call(adapter, request, opts)
  defp run(fault, _adapter, _request, _opts), do: inject(fault)

  @doc "The `:telemetry` event prefix of an LLM call."
  @spec telemetry_event() :: [atom()]
  def telemetry_event, do: @event

  defp outcome({:ok, _answer}), do: %{outcome: :ok, reason: nil}
  defp outcome({:error, {kind, _detail}}), do: %{outcome: :error, reason: kind}
  defp outcome({:error, reason}), do: %{outcome: :error, reason: reason}

  @doc "The fault named by `LLM_SIMULATE_FAILURE`, or nil."
  @spec parse_fault(String.t() | nil) :: Guard.fault() | nil
  def parse_fault("timeout"), do: :timeout
  def parse_fault("http_500"), do: :unavailable
  def parse_fault("rate_limit"), do: :rate_limited
  def parse_fault("bad_json"), do: :invalid_json
  def parse_fault(_other), do: nil

  @doc "A short sentence for the person: why the agent could not answer."
  @spec describe_error(error() | atom()) :: String.t()
  def describe_error(:not_configured), do: "No API key is set"
  def describe_error(:timeout), do: "The request timed out"
  def describe_error(:rate_limited), do: "The API is rate limiting requests"
  def describe_error(:unavailable), do: "The API is unavailable"
  def describe_error({:http_error, status}), do: "The API rejected the request (HTTP #{status})"
  def describe_error(:network), do: "The API could not be reached"
  def describe_error(:refusal), do: "The model declined to answer"
  def describe_error(:truncated), do: "The answer was cut off"
  def describe_error(:empty_response), do: "The answer was empty"
  def describe_error(:invalid_json), do: "The answer was not valid JSON"

  def describe_error(:circuit_open),
    do: "The circuit breaker is open after repeated failures, so the agent was skipped"

  def describe_error(:invalid_shape), do: "The answer did not have the expected fields"
  def describe_error(:no_valid_skills), do: "None of the suggested skills is in the skill graph"
  def describe_error(_other), do: "Something unexpected went wrong"

  # Without a guard (tests), the fault still comes from the environment.
  defp guarded(nil, _label, fun), do: fun.(parse_fault(simulated_failure()))

  defp guarded(guard, label, fun) do
    case check(guard) do
      {:ok, fault} ->
        started = System.monotonic_time(:millisecond)
        result = fun.(fault)
        ms = System.monotonic_time(:millisecond) - started
        Guard.report(guard, label, status(result), ms)
        result

      {:error, :circuit_open} = refused ->
        Guard.report_short_circuit(guard, label)
        refused

      :no_guard ->
        fun.(parse_fault(simulated_failure()))
    end
  end

  # The guard is a convenience: if it is down, calls go out unguarded.
  defp check(guard) do
    Guard.check(guard)
  catch
    :exit, _reason -> :no_guard
  end

  defp status({:ok, _answer}), do: :ok
  defp status({:error, _reason} = error), do: error

  # An injected timeout takes a moment, like a real one, so the speed of
  # an open breaker shows.
  defp inject(:timeout) do
    Process.sleep(Application.get_env(:skillpath, :llm_fault_delay_ms, 1_500))
    {:error, :timeout}
  end

  defp inject(reason), do: {:error, reason}

  # Whatever the adapter does, the caller gets the contract's shape.
  defp call(adapter, request, opts) do
    case adapter.complete(request, opts) do
      {:ok, %{} = _answer} = ok -> ok
      {:error, _reason} = error -> error
      other -> unexpected(other)
    end
  rescue
    exception ->
      Logger.warning("LLM adapter raised #{inspect(exception.__struct__)}")
      {:error, :crashed}
  catch
    kind, _value ->
      Logger.warning("LLM adapter failed with #{kind}")
      {:error, :crashed}
  end

  defp unexpected(_other) do
    Logger.warning("LLM adapter returned an unexpected value")
    {:error, :invalid_json}
  end

  defp adapter, do: Application.get_env(:skillpath, :llm_adapter, Skillpath.LLM.Anthropic)
  defp guard, do: Application.get_env(:skillpath, :llm_guard, Guard)
  defp simulated_failure, do: Application.get_env(:skillpath, :llm_simulate_failure)
end
