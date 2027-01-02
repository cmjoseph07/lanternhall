defmodule Lanternhall.Fixtures.Features.Core do
  @moduledoc false
  @behaviour Lanternhall.Platform.Feature

  alias Lanternhall.Fixtures.Features.{SearchWatch, Worker}
  alias Lanternhall.Platform.Config
  alias Lanternhall.Platform.Palette.Entry

  @impl true
  def id, do: :fixture_core

  @impl true
  def kind, do: :core

  @impl true
  def depends_on, do: []

  @impl true
  def config_keys, do: [fixture_level: &level/1]

  @impl true
  def children(config) do
    [{Agent, fn -> config.feature_config.fixture_level end}]
  end

  @impl true
  def cron(config) do
    [{"@daily", Worker, args: %{level: config.feature_config.fixture_level}}]
  end

  @impl true
  def allowed_hosts(%Config{}) do
    [
      "api.fixture-core.test",
      "api.fixture-core.test:8443",
      "localhost:4010",
      "127.0.0.1:4010",
      "localhost:#{LanternhallWeb.Endpoint.config(:http)[:port]}"
    ]
  end

  @impl true
  def credentials do
    [
      %{
        name: "fixture_feed",
        label: "Fixture feed",
        help: "The address of the feed, from its account page."
      },
      %{
        name: "fixture_token",
        label: "Fixture token",
        help: "A token that can read, from the developer settings."
      }
    ]
  end

  @impl true
  def nav_pages do
    [
      %{
        label: "Fixture core",
        path: "/fixtures/core",
        position: 30,
        icon: "hero-information-circle"
      }
    ]
  end

  @impl true
  def palette_entries do
    [
      %Entry{
        id: "fields",
        label: "Fixture fields",
        group: "Fixtures",
        keywords: ["inputs"],
        action: {:navigate, "/fixtures/core/fields"}
      }
    ]
  end

  @impl true
  def palette_search(query) do
    SearchWatch.asked(id(), query)

    for label <- ["Lab", "Lantern", "Oak lab", "Flagpole"],
        String.contains?(String.downcase(label), query) do
      %Entry{
        id: label,
        label: label,
        group: "Fixture finds",
        action: {:navigate, "/fixtures/core/fields"}
      }
    end
  end

  defp level(:error), do: {:ok, 1}
  defp level({:ok, level}) when is_integer(level) and level > 0, do: {:ok, level}
  defp level({:ok, level}), do: {:error, "must be a positive integer, got #{inspect(level)}"}
end
