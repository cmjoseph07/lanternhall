defmodule Lanternhall.Fixtures.Features.Integration do
  @moduledoc false
  @behaviour Lanternhall.Platform.Feature

  alias Lanternhall.Fixtures.Features.Worker

  @impl true
  def id, do: :fixture_integration

  @impl true
  def kind, do: :work

  @impl true
  def depends_on, do: [:fixture_core]

  @impl true
  def config_keys, do: []

  @impl true
  def cron(_config), do: [{"@hourly", Worker}]

  @impl true
  def allowed_hosts(_config), do: ["api.fixture-integration.test"]

  @impl true
  def credentials do
    [
      %{
        name: "fixture_integration_key",
        label: "Fixture integration key",
        help: "The key of the integration."
      }
    ]
  end
end
