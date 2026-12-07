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

  Setting `LLM_SIMULATE_FAILURE` to `timeout`, `http_500`, `rate_limit`
  or `bad_json` makes every call fail that way, to show the fallback
  without breaking anything.
  """

  require Logger

  @type request :: %{
          required(:system) => String.t(),
          required(:prompt) => String.t(),
          required(:schema) => map(),
          optional(:max_tokens) => pos_integer()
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

  @callback complete(request(), keyword()) :: {:ok, map()} | {:error, error()}

  @doc """
  Sends `request` to the configured adapter. Never raises: an exception
  in the adapter becomes `{:error, :crashed}`.
  """
  @spec complete(request(), keyword()) :: {:ok, map()} | {:error, error()}
  def complete(request, opts \\ []) do
    {adapter, opts} = Keyword.pop_lazy(opts, :adapter, &adapter/0)

    case simulated_failure() do
      nil -> call(adapter, request, opts)
      reason -> {:error, reason}
    end
  end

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
  def describe_error(:invalid_shape), do: "The answer did not have the expected fields"
  def describe_error(:no_valid_skills), do: "None of the suggested skills is in the skill graph"
  def describe_error(_other), do: "Something unexpected went wrong"

  defp call(adapter, request, opts) do
    adapter.complete(request, opts)
  rescue
    exception ->
      Logger.warning("LLM adapter raised #{inspect(exception.__struct__)}")
      {:error, :crashed}
  end

  defp adapter, do: Application.get_env(:skillpath, :llm_adapter, Skillpath.LLM.Anthropic)

  defp simulated_failure do
    case Application.get_env(:skillpath, :llm_simulate_failure) do
      "timeout" -> :timeout
      "http_500" -> :unavailable
      "rate_limit" -> :rate_limited
      "bad_json" -> :invalid_json
      _ -> nil
    end
  end
end
