defmodule RateTrap do
  @moduledoc """
  Public facade for RateTrap's supervised token-bucket rate limiter, ETS-backed
  sliding-window rate limiter, and 3-state circuit breaker.
  """

  alias RateTrap.CircuitBreaker
  alias RateTrap.Policy
  alias RateTrap.SlidingWindow
  alias RateTrap.TokenBucket

  @doc """
  Returns a `Registry` `:via` tuple for addressing a dynamically supervised limiter or breaker.
  """
  @spec via(term()) :: {:via, Registry, {RateTrap.Registry, term()}}
  def via(name), do: Policy.via(name)

  @doc """
  Starts a named `RateTrap.TokenBucket` under `RateTrap.LimiterSupervisor`.
  """
  @spec start_token_bucket(term(), keyword()) :: DynamicSupervisor.on_start_child()
  def start_token_bucket(name, opts \\ []) do
    child_opts = Keyword.put(opts, :name, via(name))
    spec = Supervisor.child_spec({TokenBucket, child_opts}, id: {:token_bucket, name})
    DynamicSupervisor.start_child(RateTrap.LimiterSupervisor, spec)
  end

  @doc """
  Starts a named `RateTrap.SlidingWindow` under `RateTrap.LimiterSupervisor`.
  """
  @spec start_sliding_window(term(), keyword()) :: DynamicSupervisor.on_start_child()
  def start_sliding_window(name, opts \\ []) do
    child_opts = Keyword.put(opts, :name, via(name))
    spec = Supervisor.child_spec({SlidingWindow, child_opts}, id: {:sliding_window, name})
    DynamicSupervisor.start_child(RateTrap.LimiterSupervisor, spec)
  end

  @doc """
  Starts a named `RateTrap.CircuitBreaker` under `RateTrap.LimiterSupervisor`.
  """
  @spec start_circuit_breaker(term(), keyword()) :: DynamicSupervisor.on_start_child()
  def start_circuit_breaker(name, opts \\ []) do
    child_opts = Keyword.put(opts, :name, via(name))
    spec = Supervisor.child_spec({CircuitBreaker, child_opts}, id: {:circuit_breaker, name})
    DynamicSupervisor.start_child(RateTrap.LimiterSupervisor, spec)
  end

  @doc """
  Stops a dynamically supervised limiter or circuit breaker registered under `name`.
  """
  @spec stop_limiter(term()) :: :ok | {:error, :not_found}
  def stop_limiter(name) do
    case Registry.lookup(RateTrap.Registry, name) do
      [{pid, _value}] -> DynamicSupervisor.terminate_child(RateTrap.LimiterSupervisor, pid)
      [] -> {:error, :not_found}
    end
  end

  @doc """
  Returns `true` if the rate limiter allows `cost` units for `key`, `false` otherwise.
  """
  @spec allow?(GenServer.server(), term(), number()) :: boolean()
  def allow?(server, key, cost \\ 1) when is_number(cost) and cost > 0 do
    match?({:ok, _meta}, check(server, key, cost))
  end

  @doc """
  Checks and consumes `cost` units for `key` against a `TokenBucket` or `SlidingWindow`.
  """
  @spec check(GenServer.server(), term(), number()) ::
          {:ok, map()} | {:error, :rate_limited, map()}
  def check(server, key, cost \\ 1) when is_number(cost) and cost > 0 do
    GenServer.call(server, {:check, key, cost})
  end

  @doc """
  Executes `fun` protected by the given `RateTrap.CircuitBreaker`.
  """
  @spec call(GenServer.server(), (-> term()), keyword()) :: term()
  def call(breaker, fun, opts \\ []) when is_function(fun, 0) and is_list(opts) do
    CircuitBreaker.call(breaker, fun, opts)
  end

  @doc """
  Returns the current state of the given `RateTrap.CircuitBreaker`.
  """
  @spec state(GenServer.server()) :: CircuitBreaker.breaker_state()
  def state(breaker) do
    CircuitBreaker.state(breaker)
  end

  @doc """
  Resets all state on `server` when `key` is `:all`, or clears a single `key` on a limiter.
  """
  @spec reset(GenServer.server(), term()) :: :ok
  def reset(server, key \\ :all)

  def reset(server, :all) do
    GenServer.call(server, :reset_all)
  end

  def reset(server, key) do
    GenServer.call(server, {:reset, key})
  end
end
