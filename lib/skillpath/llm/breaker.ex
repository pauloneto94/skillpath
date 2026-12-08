defmodule Skillpath.LLM.Breaker do
  @moduledoc """
  A circuit breaker for the LLM, as a pure state machine. Time is passed
  in (monotonic milliseconds), so every transition can be tested.

      closed ──(threshold failures in a row)──▶ open
      open ──(cooldown elapsed, next call)──▶ half_open (one probe call)
      half_open ──(probe succeeds)──▶ closed
      half_open ──(probe fails)──▶ open

  While open, calls are refused at once: the app answers from the graph
  without waiting on a service that is down, and the service gets room
  to recover.

  Only failures that say the service is unwell count: timeouts, 5xx,
  rate limits, dropped connections, crashes. A missing API key is not a
  service problem and leaves the breaker alone. Any other answer (even
  invalid JSON) shows the service is up, so it resets the count.
  """

  alias Skillpath.LLM

  @enforce_keys [:threshold, :cooldown_ms]
  defstruct [:threshold, :cooldown_ms, state: :closed, failures: 0, opened_at: nil]

  @type state :: :closed | :open | :half_open
  @type t :: %__MODULE__{
          threshold: pos_integer(),
          cooldown_ms: pos_integer(),
          state: state(),
          failures: non_neg_integer(),
          opened_at: integer() | nil
        }

  @doc "A closed breaker."
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    %__MODULE__{
      threshold: Keyword.get(opts, :threshold, 3),
      cooldown_ms: Keyword.get(opts, :cooldown_ms, 20_000)
    }
  end

  @doc """
  Whether a call may go out now. When the cooldown of an open breaker has
  elapsed, the call goes out as the probe and the breaker is half-open.
  """
  @spec allow(t(), integer()) :: {:allow, t()} | {:deny, non_neg_integer()}
  def allow(%__MODULE__{state: :closed} = breaker, _now), do: {:allow, breaker}

  def allow(%__MODULE__{state: :open} = breaker, now) do
    case retry_in(breaker, now) do
      0 -> {:allow, %{breaker | state: :half_open, opened_at: now}}
      wait -> {:deny, wait}
    end
  end

  # One probe at a time. A probe that never reports (its caller died)
  # stops blocking once another cooldown has passed.
  def allow(%__MODULE__{state: :half_open, opened_at: at, cooldown_ms: cooldown} = breaker, now) do
    if now - at >= cooldown,
      do: {:allow, %{breaker | opened_at: now}},
      else: {:deny, at + cooldown - now}
  end

  @doc "Updates the breaker with the result of a call."
  @spec record(t(), :ok | {:error, LLM.error() | atom()}, integer()) :: t()
  def record(breaker, :ok, _now), do: close(breaker)

  def record(%__MODULE__{state: state} = breaker, {:error, :not_configured}, _now)
      when state != :half_open,
      do: breaker

  def record(breaker, {:error, reason}, now) do
    cond do
      not counts?(reason) -> close(breaker)
      breaker.state == :half_open -> open(breaker, now)
      breaker.failures + 1 >= breaker.threshold -> open(breaker, now)
      true -> %{breaker | failures: breaker.failures + 1}
    end
  end

  @doc "Milliseconds until an open breaker lets a probe through; 0 otherwise."
  @spec retry_in(t(), integer()) :: non_neg_integer()
  def retry_in(%__MODULE__{state: :open, opened_at: at, cooldown_ms: cooldown}, now),
    do: max(at + cooldown - now, 0)

  def retry_in(_breaker, _now), do: 0

  @doc "Whether a failure reason says the service is unwell."
  @spec counts?(term()) :: boolean()
  def counts?(reason) when reason in [:timeout, :unavailable, :rate_limited, :network, :crashed],
    do: true

  def counts?({:http_error, status}) when status >= 500, do: true
  def counts?(_reason), do: false

  defp open(breaker, now),
    do: %{breaker | state: :open, opened_at: now, failures: breaker.threshold}

  defp close(breaker), do: %{breaker | state: :closed, failures: 0, opened_at: nil}
end
