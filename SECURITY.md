# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| `0.1.x` | Yes |

## Reporting a Vulnerability

Please do **not** open a public GitHub issue for security vulnerabilities. Report suspected issues privately using GitHub Security Advisories.

Include:
- Affected module and version.
- Minimal reproducing Elixir snippet or OTP configuration.
- Expected vs. actual behavior and potential impact.

## Design Notes

- `:ets` tables are created `:private` to prevent unauthorized external mutation.
- Rate-limiting keys are matched with exact identity (`=:=`) in ETS match specs.
- Circuit-breaker callbacks execute outside the `GenServer` loop to prevent denial-of-service by slow or crashing downstream calls.
