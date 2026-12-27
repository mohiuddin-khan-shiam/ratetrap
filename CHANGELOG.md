# Changelog

All notable changes to `ratetrap` are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-27

### Added
- `RateTrap.Policy` option validation and `:erlang.monotonic_time/1` clock helper.
- `RateTrap.TokenBucket` per-key burst/refill `GenServer` with injectable clock.
- `RateTrap.SlidingWindow` exact `:ets` `:duplicate_bag` sliding-window log with cleanup sweeps.
- `RateTrap.CircuitBreaker` 3-state FSM (`:closed` → `:open` → `:half_open`) with generation-guarded caller-side execution.
- `RateTrap.Application` supervision tree (`Registry` + `DynamicSupervisor`) and unified `RateTrap` facade API.
- Deterministic ExUnit suites covering token bucket, sliding window, circuit breaker, and facade supervision.
- `.formatter.exs`, `.credo.exs`, GitHub Actions CI (`ci.yml`), and scheduled maintenance check (`maintenance.yml`).
