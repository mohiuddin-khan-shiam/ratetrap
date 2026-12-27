defmodule RateTrap.MixProject do
  use Mix.Project

  @version "0.1.0"

  def project do
    [
      app: :ratetrap,
      version: @version,
      elixir: "~> 1.16",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description:
        "Fault-tolerant OTP token-bucket & sliding-window rate limiter with circuit breaker",
      package: package()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      mod: {RateTrap.Application, []}
    ]
  end

  defp deps do
    [
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      maintainers: ["S. M. Mohiuddin Khan Shiam"]
    ]
  end
end
