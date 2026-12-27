defmodule RateTrap.SlidingWindow do
  @moduledoc """
  Exact sliding-window log rate limiter backed by a private `:ets` `:duplicate_bag`.

  Each accepted hit records `{key, timestamp_ms}`. Expired entries are pruned on
  access and optionally via periodic background cleanup sweeps.
  """

  use GenServer

  alias RateTrap.Policy

  @type check_ok ::
          {:ok, %{remaining: non_neg_integer(), limit: pos_integer(), window_ms: pos_integer()}}
  @type check_error ::
          {:error, :rate_limited,
           %{remaining: non_neg_integer(), retry_after_ms: pos_integer(), limit: pos_integer()}}

  @doc """
  Starts a sliding-window rate limiter process.

  ## Options
    * `:name` - optional registered process name or `:via` tuple
    * `:limit` - maximum requests allowed per window (default: `60`)
    * `:window_ms` - sliding window length in milliseconds (default: `60_000`)
    * `:sweep_interval_ms` - optional periodic global cleanup interval in ms (default: `nil`)
    * `:clock` - 0-arity function returning monotonic ms
      (default: `:erlang.monotonic_time(:millisecond)`)
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    {gen_opts, policy_opts} = Keyword.split(opts, [:name])
    GenServer.start_link(__MODULE__, policy_opts, gen_opts)
  end

  @doc """
  Returns `true` if `cost` hits fit within the active window for `key`, `false` otherwise.
  """
  @spec allow?(GenServer.server(), term(), pos_integer()) :: boolean()
  def allow?(server, key, cost \\ 1) when is_integer(cost) and cost > 0 do
    match?({:ok, _meta}, check(server, key, cost))
  end

  @doc """
  Records `cost` hits for `key` if within the sliding window limit, or returns retry metadata.
  """
  @spec check(GenServer.server(), term(), pos_integer()) :: check_ok() | check_error()
  def check(server, key, cost \\ 1) when is_integer(cost) and cost > 0 do
    GenServer.call(server, {:check, key, cost})
  end

  @doc """
  Returns the current active request count for `key` after pruning expired timestamps.
  """
  @spec count(GenServer.server(), term()) :: non_neg_integer()
  def count(server, key) do
    GenServer.call(server, {:count, key})
  end

  @doc """
  Deletes expired entries across all keys and returns `{:ok, deleted_count}`.
  """
  @spec sweep(GenServer.server()) :: {:ok, non_neg_integer()}
  def sweep(server) do
    GenServer.call(server, :sweep)
  end

  @doc """
  Deletes all recorded timestamps for `key`.
  """
  @spec reset(GenServer.server(), term()) :: :ok
  def reset(server, key) do
    GenServer.call(server, {:reset, key})
  end

  @doc """
  Deletes all recorded timestamps for all keys.
  """
  @spec reset_all(GenServer.server()) :: :ok
  def reset_all(server) do
    GenServer.call(server, :reset_all)
  end

  @impl true
  def init(opts) do
    case Policy.validate_sliding_window(opts) do
      {:ok, cfg} ->
        table = :ets.new(__MODULE__, [:duplicate_bag, :private])
        state = Map.put(cfg, :table, table)
        schedule_sweep(state.sweep_interval_ms)
        {:ok, state}

      {:error, reason} ->
        {:stop, reason}
    end
  end

  @impl true
  def handle_call({:check, key, cost}, _from, state) do
    now = state.clock.()
    prune_key(state.table, key, now - state.window_ms)
    entries = :ets.lookup(state.table, key)
    current = length(entries)

    if current + cost <= state.limit do
      Enum.each(1..cost, fn _ -> :ets.insert(state.table, {key, now}) end)

      meta = %{
        remaining: state.limit - (current + cost),
        limit: state.limit,
        window_ms: state.window_ms
      }

      {:reply, {:ok, meta}, state}
    else
      oldest =
        entries
        |> Enum.map(fn {_k, ts} -> ts end)
        |> Enum.min(fn -> now end)

      retry_after_ms = max(1, oldest + state.window_ms - now)

      meta = %{
        remaining: max(0, state.limit - current),
        retry_after_ms: retry_after_ms,
        limit: state.limit
      }

      {:reply, {:error, :rate_limited, meta}, state}
    end
  end

  @impl true
  def handle_call({:count, key}, _from, state) do
    now = state.clock.()
    prune_key(state.table, key, now - state.window_ms)
    {:reply, length(:ets.lookup(state.table, key)), state}
  end

  @impl true
  def handle_call(:sweep, _from, state) do
    deleted = prune_all(state.table, state.clock.() - state.window_ms)
    {:reply, {:ok, deleted}, state}
  end

  @impl true
  def handle_call({:reset, key}, _from, state) do
    :ets.delete(state.table, key)
    {:reply, :ok, state}
  end

  @impl true
  def handle_call(:reset_all, _from, state) do
    :ets.delete_all_objects(state.table)
    {:reply, :ok, state}
  end

  @impl true
  def handle_info(:sweep, state) do
    _deleted = prune_all(state.table, state.clock.() - state.window_ms)
    schedule_sweep(state.sweep_interval_ms)
    {:noreply, state}
  end

  defp prune_key(table, key, cutoff) do
    match_spec = [
      {{:"$1", :"$2"}, [{:"=:=", :"$1", {:const, key}}, {:"=<", :"$2", cutoff}], [true]}
    ]

    :ets.select_delete(table, match_spec)
  end

  defp prune_all(table, cutoff) do
    match_spec = [{{:_, :"$1"}, [{:"=<", :"$1", cutoff}], [true]}]
    :ets.select_delete(table, match_spec)
  end

  defp schedule_sweep(nil), do: :ok

  defp schedule_sweep(interval_ms) do
    Process.send_after(self(), :sweep, interval_ms)
    :ok
  end
end
