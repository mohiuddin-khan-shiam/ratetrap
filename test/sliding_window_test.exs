defmodule RateTrap.SlidingWindowTest do
  use ExUnit.Case, async: true

  alias RateTrap.SlidingWindow

  defp start_clock(initial_ms \\ 0) do
    {:ok, agent} = Agent.start_link(fn -> initial_ms end)
    clock = fn -> Agent.get(agent, & &1) end
    advance = fn delta -> Agent.update(agent, &(&1 + delta)) end
    {clock, advance}
  end

  test "counts exact same-millisecond hits and slides out expired entries" do
    {clock, advance} = start_clock(100)

    pid = start_supervised!({SlidingWindow, limit: 3, window_ms: 1_000, clock: clock})

    assert {:ok, %{remaining: 2}} = SlidingWindow.check(pid, "ip:1")
    assert {:ok, %{remaining: 1}} = SlidingWindow.check(pid, "ip:1")
    assert {:ok, %{remaining: 0}} = SlidingWindow.check(pid, "ip:1")

    assert {:error, :rate_limited, %{remaining: 0, retry_after_ms: 1_000}} =
             SlidingWindow.check(pid, "ip:1")

    # 999ms later, all 3 hits are still active.
    advance.(999)
    refute SlidingWindow.allow?(pid, "ip:1")
    assert SlidingWindow.count(pid, "ip:1") == 3

    # 1ms later (1_000ms total elapsed), all 3 expire simultaneously.
    advance.(1)
    assert SlidingWindow.count(pid, "ip:1") == 0
    assert SlidingWindow.allow?(pid, "ip:1")
  end

  test "sweep deletes expired entries across all keys and isolates keys" do
    {clock, advance} = start_clock(0)

    pid = start_supervised!({SlidingWindow, limit: 2, window_ms: 500, clock: clock})

    assert SlidingWindow.allow?(pid, "a")
    assert SlidingWindow.allow?(pid, "b")

    advance.(300)
    assert SlidingWindow.allow?(pid, "b")

    advance.(200)
    assert {:ok, 2} = SlidingWindow.sweep(pid)
    assert SlidingWindow.count(pid, "a") == 0
    assert SlidingWindow.count(pid, "b") == 1
  end

  test "supports cost > 1 atomically and resets keys" do
    {clock, _advance} = start_clock(0)

    pid = start_supervised!({SlidingWindow, limit: 4, window_ms: 1_000, clock: clock})

    assert SlidingWindow.allow?(pid, "batch", 3)
    refute SlidingWindow.allow?(pid, "batch", 2)
    # Rejected request must not consume partial quota.
    assert SlidingWindow.count(pid, "batch") == 3
    assert SlidingWindow.allow?(pid, "batch", 1)

    assert :ok = SlidingWindow.reset(pid, "batch")
    assert SlidingWindow.count(pid, "batch") == 0
  end
end
