defmodule RateTrapTest do
  use ExUnit.Case, async: false

  test "supervises and drives token bucket, sliding window, and circuit breaker via facade" do
    tb_name = {:tb, System.unique_integer([:positive])}
    sw_name = {:sw, System.unique_integer([:positive])}
    cb_name = {:cb, System.unique_integer([:positive])}

    on_exit(fn ->
      RateTrap.stop_limiter(tb_name)
      RateTrap.stop_limiter(sw_name)
      RateTrap.stop_limiter(cb_name)
    end)

    fixed_clock = fn -> 10_000 end

    assert {:ok, _pid} =
             RateTrap.start_token_bucket(tb_name,
               capacity: 2,
               refill_rate: 1,
               refill_interval_ms: 60_000,
               clock: fixed_clock
             )

    tb = RateTrap.via(tb_name)
    assert RateTrap.allow?(tb, "client:1")
    assert {:ok, %{remaining: 0.0}} = RateTrap.check(tb, "client:1")
    refute RateTrap.allow?(tb, "client:1")
    assert :ok = RateTrap.reset(tb, "client:1")
    assert RateTrap.allow?(tb, "client:1")

    assert {:ok, _pid} =
             RateTrap.start_sliding_window(sw_name,
               limit: 1,
               window_ms: 60_000,
               clock: fixed_clock
             )

    sw = RateTrap.via(sw_name)
    assert RateTrap.allow?(sw, "client:2")
    refute RateTrap.allow?(sw, "client:2")
    assert :ok = RateTrap.reset(sw)
    assert RateTrap.allow?(sw, "client:2")

    assert {:ok, _pid} =
             RateTrap.start_circuit_breaker(cb_name,
               failure_threshold: 1,
               cooldown_ms: 60_000,
               clock: fixed_clock
             )

    cb = RateTrap.via(cb_name)
    assert RateTrap.state(cb) == :closed
    assert {:error, :timeout} = RateTrap.call(cb, fn -> {:error, :timeout} end)
    assert RateTrap.state(cb) == :open
    assert {:error, :circuit_open} = RateTrap.call(cb, fn -> :ok end)
    assert :ok = RateTrap.reset(cb)
    assert RateTrap.state(cb) == :closed
  end
end
