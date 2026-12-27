# Project Identity — `ratetrap`

- **Name:** `ratetrap`
- **Category:** Elixir / OTP Library — Rate Limiting & Resilience
- **Author:** S. M. Mohiuddin Khan Shiam
- **License:** MIT
- **Language / Runtime:** Elixir `~> 1.16` / OTP 26+
- **Runtime Dependencies:** None (pure Elixir/OTP: `GenServer`, `Supervisor`, `DynamicSupervisor`, `Registry`, `:ets`, `:erlang.monotonic_time/1`)
- **Dev/Test Optional Tooling:** `credo` (`~> 1.7`, `only: [:dev, :test], runtime: false`)
- **Core Modules:** `RateTrap`, `RateTrap.Application`, `RateTrap.Policy`, `RateTrap.TokenBucket`, `RateTrap.SlidingWindow`, `RateTrap.CircuitBreaker`
- **Local Verification Status:** `NOT EXECUTED LOCALLY (SDK unavailable — CI-pending)`
