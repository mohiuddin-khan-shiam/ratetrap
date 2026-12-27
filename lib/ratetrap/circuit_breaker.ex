defmodule RateTrap.CircuitBreaker do
  @moduledoc """
  Fault-tolerant 3-state circuit breaker (`:closed` -> `:open` -> `:half_open`).

  Protected functions execute inside the caller process so slow or crashing
  downstream operations never block or crash the breaker `GenServer`.
  A monotonic generation counter prevents stale in-flight results from
  corrupting newer state transitions.
  """

  use GenServer

  alias RateTrap.Policy

  @type breaker_state :: :closed | :open | :half_open

  @doc """
  Starts a circuit-breaker process.

  ## Options
    * `:name` - optional registered process name or `:via` tuple
    * `:failure_threshold` - consecutive failures before opening (default: `5`)
    * `:cooldown_ms` - time in `:open` before probing in `:half_open` (default: `30_000`)
    * `:half_open_probes` - successful probes required to close (default: `2`)
    * `:failure_predicate` - 1-arity predicate flagging failure return values
    * `:clock` - 0-arity function returning monotonic ms
      (default: `:erlang.monotonic_time(:millisecond)`)
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    {gen_opts, policy_opts} = Keyword.split(opts, [:name])
    GenServer.start_link(__MODULE__, policy_opts, gen_opts)
  end

  @doc """
  Executes `fun` inside the caller process if the circuit permits traffic.

  Returns `{:error, :circuit_open}` when open or when all half-open probe slots
  are currently in flight. Exceptions, exits, and throws are recorded as failures
  and re-raised with their original stacktrace.
  """
  @spec call(GenServer.server(), (-> term()), keyword()) :: term()
  def call(server, fun, opts \\ []) when is_function(fun, 0) and is_list(opts) do
    case GenServer.call(server, :acquire) do
      {:ok, mode, generation, default_predicate} ->
        predicate = Keyword.get(opts, :failure_predicate, default_predicate)
        execute_protected(server, fun, mode, generation, predicate)

      {:error, :circuit_open} ->
        {:error, :circuit_open}
    end
  end

  @doc """
  Returns the current circuit state (`:closed`, `:open`, or `:half_open`).
  """
  @spec state(GenServer.server()) :: breaker_state()
  def state(server) do
    GenServer.call(server, :state)
  end

  @doc """
  Returns diagnostic snapshot metrics for the circuit breaker.
  """
  @spec info(GenServer.server()) :: map()
  def info(server) do
    GenServer.call(server, :info)
  end

  @doc """
  Manually records a successful downstream call.
  """
  @spec record_success(GenServer.server()) :: :ok
  def record_success(server) do
    GenServer.call(server, :record_success)
  end

  @doc """
  Manually records a failed downstream call.
  """
  @spec record_failure(GenServer.server()) :: :ok
  def record_failure(server) do
    GenServer.call(server, :record_failure)
  end

  @doc """
  Resets the circuit breaker back to `:closed` with cleared counters.
  """
  @spec reset(GenServer.server()) :: :ok
  def reset(server) do
    GenServer.call(server, :reset_all)
  end

  @impl true
  def init(opts) do
    case Policy.validate_circuit_breaker(opts) do
      {:ok, cfg} ->
        state =
          Map.merge(cfg, %{
            status: :closed,
            failures: 0,
            half_open_successes: 0,
            half_open_in_flight: 0,
            opened_at_ms: nil,
            generation: 0
          })

        {:ok, state}

      {:error, reason} ->
        {:stop, reason}
    end
  end

  @impl true
  def handle_call(:acquire, _from, state) do
    state = maybe_transition_to_half_open(state)

    case state.status do
      :closed ->
        {:reply, {:ok, :closed, state.generation, state.failure_predicate}, state}

      :half_open ->
        if state.half_open_in_flight < state.half_open_probes do
          updated = %{state | half_open_in_flight: state.half_open_in_flight + 1}
          {:reply, {:ok, :half_open, updated.generation, updated.failure_predicate}, updated}
        else
          {:reply, {:error, :circuit_open}, state}
        end

      :open ->
        {:reply, {:error, :circuit_open}, state}
    end
  end

  @impl true
  def handle_call({:record_success, _mode, gen}, _from, state) do
    updated =
      if gen == state.generation do
        apply_success(state)
      else
        state
      end

    {:reply, :ok, updated}
  end

  @impl true
  def handle_call({:record_failure, _mode, gen}, _from, state) do
    updated =
      if gen == state.generation do
        apply_failure(state)
      else
        state
      end

    {:reply, :ok, updated}
  end

  @impl true
  def handle_call(:record_success, _from, state) do
    {:reply, :ok, apply_success(maybe_transition_to_half_open(state))}
  end

  @impl true
  def handle_call(:record_failure, _from, state) do
    {:reply, :ok, apply_failure(maybe_transition_to_half_open(state))}
  end

  @impl true
  def handle_call(:state, _from, state) do
    state = maybe_transition_to_half_open(state)
    {:reply, state.status, state}
  end

  @impl true
  def handle_call(:info, _from, state) do
    state = maybe_transition_to_half_open(state)

    snapshot = %{
      state: state.status,
      failures: state.failures,
      half_open_successes: state.half_open_successes,
      half_open_in_flight: state.half_open_in_flight,
      failure_threshold: state.failure_threshold,
      cooldown_ms: state.cooldown_ms,
      half_open_probes: state.half_open_probes,
      opened_at_ms: state.opened_at_ms,
      generation: state.generation
    }

    {:reply, snapshot, state}
  end

  @impl true
  def handle_call(:reset_all, _from, state) do
    updated = close_circuit(state)
    {:reply, :ok, updated}
  end

  defp execute_protected(server, fun, mode, generation, predicate) do
    try do
      result = fun.()

      if predicate.(result) do
        GenServer.call(server, {:record_failure, mode, generation})
      else
        GenServer.call(server, {:record_success, mode, generation})
      end

      result
    rescue
      exception ->
        GenServer.call(server, {:record_failure, mode, generation})
        reraise exception, __STACKTRACE__
    catch
      kind, reason ->
        GenServer.call(server, {:record_failure, mode, generation})
        :erlang.raise(kind, reason, __STACKTRACE__)
    end
  end

  defp maybe_transition_to_half_open(%{status: :open, opened_at_ms: opened_at} = state)
       when is_integer(opened_at) do
    now = state.clock.()

    if now - opened_at >= state.cooldown_ms do
      %{
        state
        | status: :half_open,
          half_open_successes: 0,
          half_open_in_flight: 0,
          generation: state.generation + 1
      }
    else
      state
    end
  end

  defp maybe_transition_to_half_open(state), do: state

  defp apply_success(%{status: :closed} = state) do
    %{state | failures: 0}
  end

  defp apply_success(%{status: :half_open} = state) do
    in_flight = max(0, state.half_open_in_flight - 1)
    successes = state.half_open_successes + 1

    if successes >= state.half_open_probes do
      close_circuit(state)
    else
      %{state | half_open_in_flight: in_flight, half_open_successes: successes}
    end
  end

  defp apply_success(state), do: state

  defp apply_failure(%{status: :closed} = state) do
    failures = state.failures + 1

    if failures >= state.failure_threshold do
      open_circuit(state)
    else
      %{state | failures: failures}
    end
  end

  defp apply_failure(%{status: :half_open} = state) do
    open_circuit(state)
  end

  defp apply_failure(state), do: state

  defp open_circuit(state) do
    %{
      state
      | status: :open,
        failures: 0,
        half_open_successes: 0,
        half_open_in_flight: 0,
        opened_at_ms: state.clock.(),
        generation: state.generation + 1
    }
  end

  defp close_circuit(state) do
    %{
      state
      | status: :closed,
        failures: 0,
        half_open_successes: 0,
        half_open_in_flight: 0,
        opened_at_ms: nil,
        generation: state.generation + 1
    }
  end
end
