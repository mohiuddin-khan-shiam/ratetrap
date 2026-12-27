defmodule RateTrap.Policy do
  @moduledoc """
  Shared option validation and default monotonic clock helpers for RateTrap policies.
  """

  @type clock :: (-> integer())
  @type failure_predicate :: (term() -> boolean())

  @doc """
  Default monotonic clock returning milliseconds via `:erlang.monotonic_time/1`.
  """
  @spec default_clock() :: clock()
  def default_clock do
    fn -> :erlang.monotonic_time(:millisecond) end
  end

  @doc """
  Default circuit-breaker failure predicate.

  Treats `:error` and `{:error, _}` return values as failures.
  """
  @spec default_failure_predicate() :: failure_predicate()
  def default_failure_predicate do
    fn
      :error -> true
      {:error, _reason} -> true
      _other -> false
    end
  end

  @doc """
  Builds a Registry `:via` tuple for a named RateTrap process.
  """
  @spec via(term()) :: {:via, Registry, {RateTrap.Registry, term()}}
  def via(name) do
    {:via, Registry, {RateTrap.Registry, name}}
  end

  @doc """
  Validates and normalizes `RateTrap.TokenBucket` configuration options.
  """
  @spec validate_token_bucket(keyword()) :: {:ok, map()} | {:error, term()}
  def validate_token_bucket(opts) when is_list(opts) do
    capacity = Keyword.get(opts, :capacity, 10)
    refill_rate = Keyword.get(opts, :refill_rate, 1)
    refill_interval_ms = Keyword.get(opts, :refill_interval_ms, 1_000)
    clock = Keyword.get(opts, :clock, default_clock())

    cond do
      not (is_number(capacity) and capacity > 0) ->
        {:error, {:invalid_option, :capacity, capacity}}

      not (is_number(refill_rate) and refill_rate > 0) ->
        {:error, {:invalid_option, :refill_rate, refill_rate}}

      not (is_integer(refill_interval_ms) and refill_interval_ms > 0) ->
        {:error, {:invalid_option, :refill_interval_ms, refill_interval_ms}}

      not is_function(clock, 0) ->
        {:error, {:invalid_option, :clock, clock}}

      true ->
        {:ok,
         %{
           capacity: capacity,
           refill_rate: refill_rate,
           refill_interval_ms: refill_interval_ms,
           clock: clock
         }}
    end
  end

  @doc """
  Validates and normalizes `RateTrap.SlidingWindow` configuration options.
  """
  @spec validate_sliding_window(keyword()) :: {:ok, map()} | {:error, term()}
  def validate_sliding_window(opts) when is_list(opts) do
    limit = Keyword.get(opts, :limit, 60)
    window_ms = Keyword.get(opts, :window_ms, 60_000)
    sweep_interval_ms = Keyword.get(opts, :sweep_interval_ms, nil)
    clock = Keyword.get(opts, :clock, default_clock())

    cond do
      not (is_integer(limit) and limit > 0) ->
        {:error, {:invalid_option, :limit, limit}}

      not (is_integer(window_ms) and window_ms > 0) ->
        {:error, {:invalid_option, :window_ms, window_ms}}

      not (is_nil(sweep_interval_ms) or
               (is_integer(sweep_interval_ms) and sweep_interval_ms > 0)) ->
        {:error, {:invalid_option, :sweep_interval_ms, sweep_interval_ms}}

      not is_function(clock, 0) ->
        {:error, {:invalid_option, :clock, clock}}

      true ->
        {:ok,
         %{
           limit: limit,
           window_ms: window_ms,
           sweep_interval_ms: sweep_interval_ms,
           clock: clock
         }}
    end
  end

  @doc """
  Validates and normalizes `RateTrap.CircuitBreaker` configuration options.
  """
  @spec validate_circuit_breaker(keyword()) :: {:ok, map()} | {:error, term()}
  def validate_circuit_breaker(opts) when is_list(opts) do
    failure_threshold = Keyword.get(opts, :failure_threshold, 5)
    cooldown_ms = Keyword.get(opts, :cooldown_ms, 30_000)
    half_open_probes = Keyword.get(opts, :half_open_probes, 2)
    clock = Keyword.get(opts, :clock, default_clock())
    failure_predicate = Keyword.get(opts, :failure_predicate, default_failure_predicate())

    cond do
      not (is_integer(failure_threshold) and failure_threshold > 0) ->
        {:error, {:invalid_option, :failure_threshold, failure_threshold}}

      not (is_integer(cooldown_ms) and cooldown_ms >= 0) ->
        {:error, {:invalid_option, :cooldown_ms, cooldown_ms}}

      not (is_integer(half_open_probes) and half_open_probes > 0) ->
        {:error, {:invalid_option, :half_open_probes, half_open_probes}}

      not is_function(clock, 0) ->
        {:error, {:invalid_option, :clock, clock}}

      not is_function(failure_predicate, 1) ->
        {:error, {:invalid_option, :failure_predicate, failure_predicate}}

      true ->
        {:ok,
         %{
           failure_threshold: failure_threshold,
           cooldown_ms: cooldown_ms,
           half_open_probes: half_open_probes,
           clock: clock,
           failure_predicate: failure_predicate
         }}
    end
  end
end
