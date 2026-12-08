defmodule Skillpath.LLM.BreakerTest do
  use ExUnit.Case, async: true

  alias Skillpath.LLM.Breaker

  @fail {:error, :timeout}

  defp breaker, do: Breaker.new(threshold: 3, cooldown_ms: 1_000)

  defp fail(breaker, times, now \\ 0),
    do: Enum.reduce(1..times, breaker, fn _, b -> Breaker.record(b, @fail, now) end)

  test "opens after the threshold of service failures in a row" do
    assert %{state: :closed, failures: 2} = fail(breaker(), 2)
    assert %{state: :open, opened_at: 0} = fail(breaker(), 3)
  end

  test "a success resets the count" do
    b = breaker() |> fail(2) |> Breaker.record(:ok, 0) |> fail(2)
    assert %{state: :closed, failures: 2} = b
  end

  test "only service failures count" do
    for reason <- [:timeout, :unavailable, :rate_limited, :network, :crashed, {:http_error, 503}] do
      assert Breaker.counts?(reason)
    end

    for reason <- [:invalid_json, :refusal, :truncated, {:http_error, 400}, :not_configured] do
      refute Breaker.counts?(reason)
    end

    # A bad answer shows the service is up: it resets the count.
    assert %{failures: 0} = breaker() |> fail(2) |> Breaker.record({:error, :invalid_json}, 0)
    # A missing key says nothing about the service.
    assert %{failures: 2} = breaker() |> fail(2) |> Breaker.record({:error, :not_configured}, 0)
  end

  test "an open breaker refuses calls until the cooldown, then lets one probe through" do
    open = fail(breaker(), 3, 0)

    assert {:deny, 600} = Breaker.allow(open, 400)
    assert Breaker.retry_in(open, 400) == 600

    assert {:allow, %{state: :half_open} = probing} = Breaker.allow(open, 1_000)
    assert {:deny, _} = Breaker.allow(probing, 1_200)
  end

  test "the probe closes the breaker on success and reopens it on failure" do
    {:allow, probing} = breaker() |> fail(3) |> Breaker.allow(1_000)

    assert %{state: :closed, failures: 0} = Breaker.record(probing, :ok, 1_100)
    assert %{state: :open, opened_at: 1_100} = Breaker.record(probing, @fail, 1_100)
  end

  test "a probe that never reports stops blocking after another cooldown" do
    {:allow, probing} = breaker() |> fail(3) |> Breaker.allow(1_000)
    assert {:allow, %{state: :half_open}} = Breaker.allow(probing, 2_000)
  end
end
