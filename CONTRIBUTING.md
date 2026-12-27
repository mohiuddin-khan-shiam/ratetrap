# Contributing to `ratetrap`

Thank you for your interest in contributing!

## Development Workflow

1. Fork the repository and create a feature branch from `main`.
2. Keep runtime dependencies at zero (pure Elixir/OTP stdlib only).
3. Add deterministic ExUnit tests using injectable clocks (avoid `Process.sleep/1` in tests).
4. Run formatting, strict compilation, and tests before opening a pull request:

```bash
mix format --check-formatted
mix compile --warnings-as-errors
mix test
```

## Guidelines

- Include `@moduledoc`, `@doc`, and `@spec` annotations on public modules and functions.
- Always execute protected user callbacks in the caller process, not inside `GenServer` callbacks.
