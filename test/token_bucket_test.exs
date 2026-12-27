defmodule RateTrap.TokenBucketTest do
  use ExUnit.Case, async: true

  alias RateTrap.TokenBucket

  defp start_clock(initial_ms \\ 1_000) do
    {:ok, agent} = Agent.start_link(fn -> initial_ms end)
    clock = fn -> Agent.get(agent, & &1) end
    advance = fn delta -> Agent.update(agent, &(&1 + delta)) end
    {clock, advance}
  end

  test "enforces burst capacity and refills deterministically" do
    {clock, advance} = start_clock(0)

    pid =
      start_supervised!(
        {TokenBucket, capacity: 3, refill_rate: 1, refill_interval_ms: 1_000, clock: clock}
      )

    assert {:ok, %{remaining: r1, capacity: 3}} = TokenBucket.check(pid, "user:1")
    assert r1 == 2.0
    assert TokenBucket.allow?(pid, "user:1")
    assert TokenBucket.allow?(pid, "user:1")

    assert {:error, :rate_limited, %{remaining: 0.0, retry_after_ms: retry_ms}} =
             TokenBucket.check(pid, "user:1")

    assert retry_ms == 1_000

    # Advancing 500ms yields 0.5 tokens — still insufficient for cost 1.
    advance.(500)

    assert {:error, :rate_limited, %{remaining: r_half, retry_after_ms: 500}} =
             TokenBucket.check(pid, "user:1")

    assert r_half == 0.5

    # Advancing another 500ms yields 1.0 token total.
    advance.(500)
    assert {:ok, %{remaining: 0.0}} = TokenBucket.check(pid, "user:1")
  end

  test "isolates keys, supports multi-token cost, and resets cleanly" do
    {clock, _advance} = start_clock(10_000)

    pid =
      start_supervised!(
        {TokenBucket, capacity: 5, refill_rate: 1, refill_interval_ms: 1_000, clock: clock}
      )

    assert TokenBucket.allow?(pid, "a", 4)
    refute TokenBucket.allow?(pid, "a", 2)
    assert TokenBucket.allow?(pid, "b", 5)

    assert TokenBucket.stats(pid).keys == 2
    assert :ok = TokenBucket.reset(pid, "a")
    assert TokenBucket.allow?(pid, "a", 5)

    assert :ok = TokenBucket.reset_all(pid)
    assert TokenBucket.stats(pid).keys == 0
  end

  test "caps refill at burst capacity and tolerates backward clock jumps" do
    {clock, advance} = start_clock(5_000)

    pid =
      start_supervised!(
        {TokenBucket, capacity: 2, refill_rate: 1, refill_interval_ms: 100, clock: clock}
      )

    assert TokenBucket.allow?(pid, "k")
    advance.(60_000)
    assert {:ok, %{remaining: 1.0}} = TokenBucket.check(pid, "k")

    # Simulate backward clock skew; no negative refill or crash.
    advance.(-10_000)
    assert {:ok, %{remaining: 0.0}} = TokenBucket.check(pid, "k")
    refute TokenBucket.allow?(pid, "k")
  end
end
