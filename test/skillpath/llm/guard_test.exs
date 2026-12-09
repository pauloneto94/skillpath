defmodule Skillpath.LLM.GuardTest do
  use ExUnit.Case, async: true

  alias Skillpath.LLM
  alias Skillpath.LLM.{Fake, Guard}

  @request %{system: "s", prompt: "p", schema: %{}}

  setup do
    name = :"guard_#{System.unique_integer([:positive])}"
    pubsub = :"pubsub_#{System.unique_integer([:positive])}"
    start_supervised!({Phoenix.PubSub, name: pubsub})
    start_supervised!({Guard, name: name, pubsub: pubsub, threshold: 2, cooldown_ms: 60_000})
    Phoenix.PubSub.subscribe(pubsub, Guard.topic())
    %{guard: name}
  end

  defp call(guard, answer),
    do:
      LLM.complete(@request,
        guard: guard,
        adapter: Fake,
        respond: fn _ -> answer end,
        label: "Test"
      )

  test "logs each call and publishes the new state", %{guard: guard} do
    assert {:ok, %{"a" => 1}} = call(guard, {:ok, %{"a" => 1}})
    assert_receive {:llm_guard, %{state: :closed, events: [%{label: "Test", result: :agent}]}}

    assert {:error, :timeout} = call(guard, {:error, :timeout})
    assert_receive {:llm_guard, %{failures: 1, events: [%{result: {:fallback, :timeout}} | _]}}
  end

  test "once open, calls are skipped without reaching the adapter", %{guard: guard} do
    call(guard, {:error, :unavailable})
    call(guard, {:error, :unavailable})
    assert_receive {:llm_guard, %{state: :open}}

    respond = fn _ ->
      send(self(), :adapter_called)
      {:ok, %{}}
    end

    assert {:error, :circuit_open} =
             LLM.complete(@request, guard: guard, adapter: Fake, respond: respond)

    refute_received :adapter_called
    assert_receive {:llm_guard, %{stats: %{short_circuit: 1}}}
  end

  test "an injected fault fails every call, and counts toward the breaker", %{guard: guard} do
    :ok = Guard.set_fault(guard, :unavailable)
    assert Guard.fault(guard) == :unavailable

    assert {:error, :unavailable} = call(guard, {:ok, %{}})
    assert {:error, :unavailable} = call(guard, {:ok, %{}})
    assert %{state: :open, fault: :unavailable} = Guard.snapshot(guard)

    :ok = Guard.reset(guard)
    :ok = Guard.set_fault(guard, nil)
    assert %{state: :closed, events: [], stats: %{calls: 0}} = Guard.snapshot(guard)
    assert {:ok, _} = call(guard, {:ok, %{}})
  end

  test "calls still go out when the guard is not running" do
    assert {:ok, %{}} = call(:no_such_guard, {:ok, %{}})
    assert Guard.status(:no_such_guard) == nil
  end

  test "a stray message does not take the guard down", %{guard: guard} do
    call(guard, {:error, :unavailable})
    pid = GenServer.whereis(guard)
    send(pid, :unexpected)

    assert %{failures: 1} = Guard.snapshot(guard)
    assert GenServer.whereis(guard) == pid
  end

  @tag :capture_log
  test "an adapter that throws or answers out of contract still gets a tagged error",
       %{guard: guard} do
    assert {:error, :invalid_json} = call_with(guard, fn _ -> :what end)
    assert {:error, :crashed} = call_with(guard, fn _ -> throw(:boom) end)
    assert {:error, :crashed} = call_with(guard, fn _ -> exit(:boom) end)
    assert %{stats: %{fallback: 3}} = Guard.snapshot(guard)
  end

  defp call_with(guard, respond),
    do: LLM.complete(@request, guard: guard, adapter: Fake, respond: respond)

  test "every call is a telemetry span with its outcome and reason", %{guard: guard} do
    ref = :telemetry_test.attach_event_handlers(self(), [LLM.telemetry_event() ++ [:stop]])
    on_exit(fn -> :telemetry.detach(ref) end)
    label = "Telemetry #{System.unique_integer([:positive])}"

    request = fn answer ->
      LLM.complete(@request,
        guard: guard,
        adapter: Fake,
        label: label,
        respond: fn _ -> answer end
      )
    end

    request.({:ok, %{}})

    assert_receive {[:skillpath, :llm, :call, :stop], ^ref, %{duration: duration},
                    %{label: ^label, outcome: :ok, reason: nil}}

    assert is_integer(duration)

    request.({:error, {:http_error, 404}})

    assert_receive {_event, ^ref, _measurements,
                    %{label: ^label, outcome: :error, reason: :http_error}}

    request.({:error, :timeout})
    assert_receive {_event, ^ref, _measurements, %{label: ^label, reason: :timeout}}

    # A 404 does not count toward the breaker; two timeouts open it, and
    # the call it skips is reported too.
    request.({:error, :timeout})
    request.({:ok, %{}})
    assert_receive {_event, ^ref, _measurements, %{label: ^label, reason: :circuit_open}}
  end

  test "fault names come from a fixed list" do
    assert Guard.fault_named("timeout") == {:ok, :timeout}
    assert Guard.fault_named("none") == {:ok, nil}
    assert Guard.fault_named("rm -rf") == :error
  end
end
