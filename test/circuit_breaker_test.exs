defmodule RateTrap.CircuitBreakerTest do
  use ExUnit.Case, async: true

  alias RateTrap.CircuitBreaker

  defp start_clock(initial_ms \\ 0) do
    {:ok, agent} = Agent.start_link(fn -> initial_ms end)
    clock = fn -> Agent.get(agent, & &1) end
    advance = fn delta -> Agent.update(agent, &(&1 + delta)) end
    {clock, advance}
  end

  test "transitions closed -> open -> half_open -> closed after successful probes" do
    {clock, advance} = start_clock(0)

    pid =
      start_supervised!(
        {CircuitBreaker,
         failure_threshold: 2, cooldown_ms: 5_000, half_open_probes: 2, clock: clock}
      )

    assert CircuitBreaker.state(pid) == :closed
    assert {:error, :boom} = CircuitBreaker.call(pid, fn -> {:error, :boom} end)
    assert CircuitBreaker.state(pid) == :closed

    assert {:error, :boom} = CircuitBreaker.call(pid, fn -> {:error, :boom} end)
    assert CircuitBreaker.state(pid) == :open

    # Calls while open short-circuit without executing the function.
    assert {:error, :circuit_open} =
             CircuitBreaker.call(pid, fn -> flunk("must not run while open") end)

    advance.(5_000)
    assert CircuitBreaker.state(pid) == :half_open

    assert {:ok, :p1} = CircuitBreaker.call(pid, fn -> {:ok, :p1} end)
    assert CircuitBreaker.state(pid) == :half_open

    assert {:ok, :p2} = CircuitBreaker.call(pid, fn -> {:ok, :p2} end)
    assert CircuitBreaker.state(pid) == :closed
  end

  test "re-opens immediately on half_open failure and resets counters on success" do
    {clock, advance} = start_clock(0)

    pid =
      start_supervised!(
        {CircuitBreaker,
         failure_threshold: 2, cooldown_ms: 1_000, half_open_probes: 2, clock: clock}
      )

    assert :ok = CircuitBreaker.record_failure(pid)
    assert :ok = CircuitBreaker.record_success(pid)
    assert CircuitBreaker.info(pid).failures == 0

    assert :ok = CircuitBreaker.record_failure(pid)
    assert :ok = CircuitBreaker.record_failure(pid)
    assert CircuitBreaker.state(pid) == :open

    advance.(1_000)
    assert CircuitBreaker.state(pid) == :half_open
    assert :ok = CircuitBreaker.record_failure(pid)
    assert CircuitBreaker.state(pid) == :open
  end

  test "records raised exceptions as failures and re-raises them" do
    {clock, _advance} = start_clock(0)

    pid =
      start_supervised!(
        {CircuitBreaker,
         failure_threshold: 1, cooldown_ms: 1_000, half_open_probes: 1, clock: clock}
      )

    assert_raise RuntimeError, "downstream crash", fn ->
      CircuitBreaker.call(pid, fn -> raise "downstream crash" end)
    end

    assert CircuitBreaker.state(pid) == :open
    assert :ok = CircuitBreaker.reset(pid)
    assert CircuitBreaker.state(pid) == :closed
  end
end
