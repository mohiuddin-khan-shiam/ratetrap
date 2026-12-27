# Roadmap

## v0.2.0
- Optional idle-key eviction TTL for `RateTrap.TokenBucket`.
- `:telemetry` hook support (optional dependency) for allow/deny/open/close events.
- Property-based tests for refill monotonicity and sliding-window boundary invariants.

## v0.3.0
- Sharded ETS partition option for extreme multi-core contention.
- Distributed rate-limit adapter interface.
