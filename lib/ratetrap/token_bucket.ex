defmodule RateTrap.TokenBucket do
  @moduledoc """
  Per-key token-bucket rate limiter backed by a `GenServer`.

  Supports burst capacity, fractional refill over arbitrary intervals, and an
  injectable 0-arity monotonic clock for deterministic unit testing.
  """

  use GenServer

  alias RateTrap.Policy

  @type check_ok ::
          {:ok, %{remaining: float(), capacity: number(), reset_in_ms: non_neg_integer()}}
  @type check_error ::
          {:error, :rate_limited, %{remaining: float(), retry_after_ms: pos_integer()}}

  @doc """
  Starts a token-bucket rate limiter process.

  ## Options
    * `:name` - optional registered process name or `:via` tuple
    * `:capacity` - maximum burst tokens per key (default: `10`)
    * `:refill_rate` - tokens added per interval (default: `1`)
    * `:refill_interval_ms` - refill interval in milliseconds (default: `1_000`)
    * `:clock` - 0-arity function returning monotonic ms
      (default: `:erlang.monotonic_time(:millisecond)`)
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    {gen_opts, policy_opts} = Keyword.split(opts, [:name])
    GenServer.start_link(__MODULE__, policy_opts, gen_opts)
  end

  @doc """
  Returns `true` if `cost` tokens can be consumed for `key`, `false` otherwise.
  """
  @spec allow?(GenServer.server(), term(), number()) :: boolean()
  def allow?(server, key, cost \\ 1) when is_number(cost) and cost > 0 do
    match?({:ok, _meta}, check(server, key, cost))
  end

  @doc """
  Attempts to consume `cost` tokens for `key` and returns remaining quota or retry metadata.
  """
  @spec check(GenServer.server(), term(), number()) :: check_ok() | check_error()
  def check(server, key, cost \\ 1) when is_number(cost) and cost > 0 do
    GenServer.call(server, {:check, key, cost})
  end

  @doc """
  Clears the bucket state for a single `key`.
  """
  @spec reset(GenServer.server(), term()) :: :ok
  def reset(server, key) do
    GenServer.call(server, {:reset, key})
  end

  @doc """
  Clears all tracked key buckets.
  """
  @spec reset_all(GenServer.server()) :: :ok
  def reset_all(server) do
    GenServer.call(server, :reset_all)
  end

  @doc """
  Returns summary metadata about the token-bucket limiter.
  """
  @spec stats(GenServer.server()) :: map()
  def stats(server) do
    GenServer.call(server, :stats)
  end

  @impl true
  def init(opts) do
    case Policy.validate_token_bucket(opts) do
      {:ok, cfg} ->
        state = Map.put(cfg, :buckets, %{})
        {:ok, state}

      {:error, reason} ->
        {:stop, reason}
    end
  end

  @impl true
  def handle_call({:check, key, cost}, _from, state) do
    now = state.clock.()
    rate_per_ms = state.refill_rate / state.refill_interval_ms
    capacity_f = state.capacity * 1.0

    {prev_tokens, last_ms} = Map.get(state.buckets, key, {capacity_f, now})
    elapsed = max(0, now - last_ms)
    refilled = min(capacity_f, prev_tokens + elapsed * rate_per_ms)
    updated_ts = max(now, last_ms)

    if refilled >= cost do
      remaining = refilled - cost
      reset_in_ms = ceil_ms((capacity_f - remaining) / rate_per_ms)
      buckets = Map.put(state.buckets, key, {remaining, updated_ts})

      meta = %{
        remaining: remaining,
        capacity: state.capacity,
        reset_in_ms: reset_in_ms
      }

      {:reply, {:ok, meta}, %{state | buckets: buckets}}
    else
      deficit = cost - refilled
      retry_after_ms = max(1, ceil_ms(deficit / rate_per_ms))
      buckets = Map.put(state.buckets, key, {refilled, updated_ts})

      meta = %{
        remaining: refilled,
        retry_after_ms: retry_after_ms
      }

      {:reply, {:error, :rate_limited, meta}, %{state | buckets: buckets}}
    end
  end

  @impl true
  def handle_call({:reset, key}, _from, state) do
    {:reply, :ok, %{state | buckets: Map.delete(state.buckets, key)}}
  end

  @impl true
  def handle_call(:reset_all, _from, state) do
    {:reply, :ok, %{state | buckets: %{}}}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    reply = %{
      keys: map_size(state.buckets),
      capacity: state.capacity,
      refill_rate: state.refill_rate,
      refill_interval_ms: state.refill_interval_ms
    }

    {:reply, reply, state}
  end

  defp ceil_ms(value) when value <= 0, do: 0
  defp ceil_ms(value), do: ceil(value)
end
