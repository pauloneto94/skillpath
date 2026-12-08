defmodule Skillpath.LLM.Anthropic do
  @moduledoc """
  `Skillpath.LLM` adapter for the Claude Messages API, over Req.

  The answer is constrained with structured outputs
  (`output_config.format`), so a well-behaved response is always JSON
  that matches the schema; the caller still validates it.

  Configuration (`config :skillpath, Skillpath.LLM.Anthropic`), set from
  the environment in `config/runtime.exs`:

    * `:api_key` — from `ANTHROPIC_API_KEY`; never logged or stored
    * `:model` — from `LLM_MODEL`, default `claude-opus-5-5`
    * `:receive_timeout` — milliseconds, default 30 000; a request can
      ask for more with `timeout_ms`
    * `:retry_delay_ms` — wait before the single retry, default 1 000
    * `:req_options` — extra Req options (tests plug in `Req.Test`)

  A 429, 5xx or 529, or a dropped connection, is retried once. A
  timeout is not: the person is already waiting.
  """

  @behaviour Skillpath.LLM

  @url "https://api.anthropic.com/v1/messages"
  @api_version "2026-10-21"
  @default_model "claude-opus-5-5"
  @max_tokens 16_000
  @retry_statuses [429, 500, 502, 503, 504, 529]
  @max_retry_after_ms 5_000

  # Models that accept server-side fallbacks: if the model declines, the
  # API re-runs the request on a fallback model inside the same call.
  @fallback_models ~w(claude-opus-5-5 claude-opus-5 claude-sonnet-5-5 claude-fable-5-1 claude-fable-5-2)
  @fallback_beta "server-side-fallback-2026-07-01"

  @impl true
  def complete(request, opts \\ []) do
    config = Keyword.merge(Application.get_env(:skillpath, __MODULE__, []), opts)

    case Keyword.get(config, :api_key) do
      key when is_binary(key) and key != "" ->
        config = put_timeout(config, request)

        request
        |> body(Keyword.get(config, :model) || @default_model)
        |> post(key, config)
        |> handle_response()

      _ ->
        {:error, :not_configured}
    end
  end

  # A request may ask for more time than the default (a long answer).
  defp put_timeout(config, %{timeout_ms: ms}) when is_integer(ms),
    do: Keyword.put(config, :receive_timeout, ms)

  defp put_timeout(config, _request), do: config

  defp body(request, model) do
    %{
      model: model,
      max_tokens: Map.get(request, :max_tokens, @max_tokens),
      system: request.system,
      messages: [%{role: "user", content: request.prompt}],
      output_config: %{
        effort: "low",
        format: %{type: "json_schema", schema: request.schema}
      }
    }
    |> put_fallbacks(model)
  end

  defp put_fallbacks(body, model) when model in @fallback_models,
    do: Map.put(body, :fallbacks, "default")

  defp put_fallbacks(body, _model), do: body

  defp post(body, key, config) do
    retry_delay = Keyword.get(config, :retry_delay_ms, 1_000)

    headers =
      [{"x-api-key", key}, {"anthropic-version", @api_version}] ++
        if Map.has_key?(body, :fallbacks), do: [{"anthropic-beta", @fallback_beta}], else: []

    [
      url: @url,
      json: body,
      headers: headers,
      receive_timeout: Keyword.get(config, :receive_timeout, 30_000),
      retry: fn _request, result -> retry(result, retry_delay) end,
      max_retries: 1,
      retry_log_level: false
    ]
    |> Req.new()
    |> Req.merge(Keyword.get(config, :req_options, []))
    |> Req.post()
  end

  defp retry(%Req.Response{status: status} = response, delay) when status in @retry_statuses,
    do: {:delay, retry_after(response, delay)}

  defp retry(%Req.TransportError{reason: :timeout}, _delay), do: false
  defp retry(%Req.TransportError{}, delay), do: {:delay, delay}
  defp retry(_result, _delay), do: false

  # Honours a short `retry-after`; a long one is not worth the wait.
  defp retry_after(response, default) do
    with [value | _] <- Req.Response.get_header(response, "retry-after"),
         {seconds, ""} <- Integer.parse(value) do
      min(seconds * 1_000, @max_retry_after_ms)
    else
      _ -> default
    end
  end

  defp handle_response({:ok, %Req.Response{status: 200, body: body}}), do: parse_message(body)
  defp handle_response({:ok, %Req.Response{status: 429}}), do: {:error, :rate_limited}

  defp handle_response({:ok, %Req.Response{status: status}}) when status >= 500,
    do: {:error, :unavailable}

  defp handle_response({:ok, %Req.Response{status: status}}), do: {:error, {:http_error, status}}
  defp handle_response({:error, %Req.TransportError{reason: :timeout}}), do: {:error, :timeout}
  defp handle_response({:error, %Req.TransportError{}}), do: {:error, :network}
  defp handle_response({:error, _exception}), do: {:error, :crashed}

  defp parse_message(body) when is_binary(body) do
    case JSON.decode(body) do
      {:ok, message} when is_map(message) -> parse_message(message)
      _ -> {:error, :invalid_json}
    end
  end

  defp parse_message(%{"stop_reason" => "refusal"}), do: {:error, :refusal}
  defp parse_message(%{"stop_reason" => "max_tokens"}), do: {:error, :truncated}

  defp parse_message(%{"content" => content}) when is_list(content) do
    # Thinking blocks come first; the answer is in the text blocks.
    text = for %{"type" => "text", "text" => text} <- content, into: "", do: text

    case String.trim(text) do
      "" -> {:error, :empty_response}
      text -> decode_answer(text)
    end
  end

  defp parse_message(_message), do: {:error, :empty_response}

  defp decode_answer(text) do
    case JSON.decode(text) do
      {:ok, answer} when is_map(answer) -> {:ok, answer}
      _ -> {:error, :invalid_json}
    end
  end
end
