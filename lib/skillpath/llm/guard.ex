defmodule Skillpath.LLM.Guard do
  @moduledoc """
  Watches every LLM call: it owns the circuit breaker
  (`Skillpath.LLM.Breaker`), the fault injection used in demos, and a
  short log of recent calls, and it publishes each change on PubSub so
  the page can show the agent's health live.

  `Skillpath.LLM.complete/2` asks it before a call (`check/1`) and tells
  it the result after (`report/4`). The call itself runs in the caller's
  process, so the guard never waits on the network.

  Fault injection (`set_fault/2`) makes every call fail in a chosen way
  (`:timeout`, `:unavailable`, `:rate_limited`, `:invalid_json`). It
  starts from `LLM_SIMULATE_FAILURE` and can be changed at runtime from
  the page when `config :skillpath, :chaos_controls` is on.
  """

  use GenServer

  alias Skillpath.LLM.Breaker

  @topic "llm_guard"
  @max_events 12
  @faults [:timeout, :unavailable, :rate_limited, :invalid_json]

  @type fault :: :timeout | :unavailable | :rate_limited | :invalid_json

  @type event :: %{
          id: pos_integer(),
          at: DateTime.t(),
          label: String.t(),
          result: :agent | :short_circuit | {:fallback, term()},
          ms: non_neg_integer()
        }

  @type snapshot :: %{
          state: Breaker.state(),
          failures: non_neg_integer(),
          threshold: pos_integer(),
          retry_in_ms: non_neg_integer(),
          fault: fault() | nil,
          events: [event()],
          stats: %{
            calls: non_neg_integer(),
            agent: non_neg_integer(),
            fallback: non_neg_integer(),
            short_circuit: non_neg_integer()
          }
        }

  ## API

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc "The PubSub topic for `{:llm_guard, snapshot}` messages."
  @spec topic() :: String.t()
  def topic, do: @topic

  @doc "The fault kinds that can be injected."
  @spec faults() :: [atom()]
  def faults, do: @faults

  @doc """
  `{:ok, fault}` when a call may go out (`fault` is the injected fault,
  or nil), `{:error, :circuit_open}` when the breaker refuses it. One
  call, so the answer and the fault are read together.
  """
  @spec check(GenServer.server()) :: {:ok, fault() | nil} | {:error, :circuit_open}
  def check(guard), do: GenServer.call(guard, :check)

  @doc "The injected fault, or nil."
  @spec fault(GenServer.server()) :: fault() | nil
  def fault(guard), do: GenServer.call(guard, :fault)

  @doc "Injects a fault into every call (nil to stop)."
  @spec set_fault(GenServer.server(), fault() | nil) :: :ok
  def set_fault(guard, fault) when fault in [nil | @faults],
    do: GenServer.call(guard, {:set_fault, fault})

  @doc "Records the result of a call."
  @spec report(GenServer.server(), String.t(), :ok | {:error, term()}, non_neg_integer()) :: :ok
  def report(guard, label, result, ms), do: GenServer.cast(guard, {:report, label, result, ms})

  @doc "Records a call the breaker refused."
  @spec report_short_circuit(GenServer.server(), String.t()) :: :ok
  def report_short_circuit(guard, label), do: GenServer.cast(guard, {:short_circuit, label})

  @doc "Closes the breaker and clears the log."
  @spec reset(GenServer.server()) :: :ok
  def reset(guard), do: GenServer.call(guard, :reset)

  @doc "The current state, for display."
  @spec snapshot(GenServer.server()) :: snapshot()
  def snapshot(guard), do: GenServer.call(guard, :snapshot)

  @doc "Like `snapshot/1`, but nil when the guard is not running."
  @spec status(GenServer.server()) :: snapshot() | nil
  def status(guard) do
    snapshot(guard)
  catch
    :exit, _reason -> nil
  end

  @doc "The fault named by `name` (as a string), or nil; `\"none\"` is nil too."
  @spec fault_named(String.t()) :: {:ok, fault() | nil} | :error
  def fault_named("none"), do: {:ok, nil}

  def fault_named(name) do
    case Enum.find(@faults, &(Atom.to_string(&1) == name)) do
      nil -> :error
      fault -> {:ok, fault}
    end
  end

  ## Server

  @impl true
  def init(opts) do
    {:ok,
     %{
       breaker: Breaker.new(opts),
       fault: Keyword.get(opts, :fault),
       pubsub: Keyword.get(opts, :pubsub, Skillpath.PubSub),
       events: [],
       next_id: 1,
       stats: %{calls: 0, agent: 0, fallback: 0, short_circuit: 0},
       timer: nil
     }}
  end

  @impl true
  def handle_call(:check, _from, state) do
    case Breaker.allow(state.breaker, now()) do
      {:allow, breaker} ->
        state = %{state | breaker: breaker}
        if breaker.state == :half_open, do: publish(state)
        {:reply, {:ok, state.fault}, state}

      {:deny, _wait} ->
        {:reply, {:error, :circuit_open}, state}
    end
  end

  def handle_call(:fault, _from, state), do: {:reply, state.fault, state}

  def handle_call({:set_fault, fault}, _from, state) do
    state = %{state | fault: fault}
    publish(state)
    {:reply, :ok, state}
  end

  def handle_call(:reset, _from, state) do
    if state.timer, do: Process.cancel_timer(state.timer)

    state = %{
      state
      | timer: nil,
        breaker:
          Breaker.new(threshold: state.breaker.threshold, cooldown_ms: state.breaker.cooldown_ms),
        events: [],
        stats: %{calls: 0, agent: 0, fallback: 0, short_circuit: 0}
    }

    publish(state)
    {:reply, :ok, state}
  end

  def handle_call(:snapshot, _from, state), do: {:reply, to_snapshot(state), state}

  @impl true
  def handle_cast({:report, label, result, ms}, state) do
    was = state.breaker.state
    breaker = Breaker.record(state.breaker, result, now())

    outcome =
      case result do
        :ok -> :agent
        {:error, reason} -> {:fallback, reason}
      end

    state =
      %{state | breaker: breaker}
      |> log(label, outcome, ms)
      |> count(if(outcome == :agent, do: :agent, else: :fallback))
      |> schedule_reopen(was)

    publish(state)
    {:noreply, state}
  end

  def handle_cast({:short_circuit, label}, state) do
    state = state |> log(label, :short_circuit, 0) |> count(:short_circuit)
    publish(state)
    {:noreply, state}
  end

  # The cooldown has elapsed: tell the page the next call will probe.
  @impl true
  def handle_info(:cooldown_over, state) do
    state = %{state | timer: nil}
    publish(state)
    {:noreply, state}
  end

  # A stray message must not take the breaker's state down with it.
  def handle_info(_message, state), do: {:noreply, state}

  defp schedule_reopen(%{breaker: %{state: :open} = breaker} = state, was) when was != :open do
    if state.timer, do: Process.cancel_timer(state.timer)
    %{state | timer: Process.send_after(self(), :cooldown_over, breaker.cooldown_ms)}
  end

  defp schedule_reopen(state, _was), do: state

  defp log(state, label, result, ms) do
    event = %{id: state.next_id, at: DateTime.utc_now(), label: label, result: result, ms: ms}
    %{state | events: Enum.take([event | state.events], @max_events), next_id: state.next_id + 1}
  end

  defp count(state, key) do
    stats = state.stats |> Map.update!(key, &(&1 + 1)) |> Map.update!(:calls, &(&1 + 1))
    %{state | stats: stats}
  end

  defp publish(state) do
    Phoenix.PubSub.broadcast(state.pubsub, @topic, {:llm_guard, to_snapshot(state)})
  end

  defp to_snapshot(%{breaker: breaker} = state) do
    %{
      state: breaker.state,
      failures: breaker.failures,
      threshold: breaker.threshold,
      retry_in_ms: Breaker.retry_in(breaker, now()),
      fault: state.fault,
      events: state.events,
      stats: state.stats
    }
  end

  defp now, do: System.monotonic_time(:millisecond)
end
