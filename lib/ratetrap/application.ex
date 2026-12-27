defmodule RateTrap.Application do
  @moduledoc """
  OTP application supervision tree for RateTrap.

  Starts a unique `Registry` (`RateTrap.Registry`) and a `DynamicSupervisor`
  (`RateTrap.LimiterSupervisor`) under `RateTrap.Supervisor`.
  """

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      {Registry, keys: :unique, name: RateTrap.Registry},
      {DynamicSupervisor, strategy: :one_for_one, name: RateTrap.LimiterSupervisor}
    ]

    opts = [strategy: :one_for_one, name: RateTrap.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
