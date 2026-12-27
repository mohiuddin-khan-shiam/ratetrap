# ratetrap

Fault-tolerant Elixir/OTP supervision-tree token-bucket rate limiter, ETS-backed sliding-window log rate limiter, and 3-state circuit breaker with **zero mandatory runtime Hex dependencies**.

> **Local Verification Status:** `NOT EXECUTED LOCALLY (SDK unavailable — CI-pending)`
> Neither `elixir` nor `mix` is installed on the authoring Windows machine. All modules, OTP callbacks, ETS match specs, and ExUnit tests have been hand-audited and wired to GitHub Actions CI (`mix format --check-formatted`, `mix compile --warnings-as-errors`, `mix test`).

## Features

- **`RateTrap.TokenBucket` (`GenServer`)**
  - Per-key burst capacity and fractional refill over configurable intervals.
  - Tolerates backward clock jumps safely and caps refills at burst capacity.
  - Supports multi-token costs and injectable 0-arity monotonic clocks for deterministic unit tests.
- **`RateTrap.SlidingWindow` (`GenServer` + private `:ets` `:duplicate_bag`)**
  - Exact sliding-window log preserving concurrent same-millisecond hits.
  - Atomic check-and-insert (zero partial quota consumed on rejection).
  - On-access key pruning, explicit `sweep/1`, and optional periodic background sweeps.
- **`RateTrap.CircuitBreaker` (`GenServer`)**
  - 3-state FSM: `:closed` → `:open` → `:half_open` → `:closed` (or back to `:open` on probe failure).
  - Executes protected functions inside the **caller process** so slow or crashing downstreams never block or crash the breaker process.
  - Monotonic generation counter discards stale in-flight outcomes after resets or state transitions.
- **`RateTrap.Application` & `RateTrap` Facade**
  - Unique `Registry` (`RateTrap.Registry`) + `DynamicSupervisor` (`RateTrap.LimiterSupervisor`) under `RateTrap.Supervisor`.
  - Unified facade API: `allow?/3`, `check/3`, `call/3`, `state/1`, `reset/2`.

## Project Layout

```text
ratetrap/
├── mix.exs
├── .formatter.exs
├── .credo.exs
├── lib/
│   ├── ratetrap.ex
│   └── ratetrap/
│       ├── application.ex
│       ├── policy.ex
│       ├── token_bucket.ex
│       ├── sliding_window.ex
│       └── circuit_breaker.ex
├── test/
│   ├── test_helper.exs
│   ├── token_bucket_test.exs
│   ├── sliding_window_test.exs
│   ├── circuit_breaker_test.exs
│   └── ratetrap_test.exs
└── .github/workflows/
    ├── ci.yml
    └── maintenance.yml
```

## Quick Start

Requires **Elixir 1.16+** and **OTP 26+**.

```bash
mix deps.get
mix format --check-formatted
mix compile --warnings-as-errors
mix test
```

## Usage Example

```elixir
# Start a supervised token bucket
{:ok, _pid} =
  RateTrap.start_token_bucket(:api_users,
    capacity: 10,
    refill_rate: 2,
    refill_interval_ms: 1_000
  )

tb = RateTrap.via(:api_users)
RateTrap.allow?(tb, "user:42")     # => true
RateTrap.check(tb, "user:42", 2)   # => {:ok, %{remaining: 7.0, capacity: 10, reset_in_ms: 1500}}

# Start a supervised circuit breaker
{:ok, _pid} =
  RateTrap.start_circuit_breaker(:payments,
    failure_threshold: 5,
    cooldown_ms: 30_000,
    half_open_probes: 2
  )

cb = RateTrap.via(:payments)
RateTrap.call(cb, fn -> {:ok, :charged} end)
RateTrap.state(cb)                 # => :closed
```

## License

MIT — © 2026 S. M. Mohiuddin Khan Shiam. See [LICENSE](LICENSE).
