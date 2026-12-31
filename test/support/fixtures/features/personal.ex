defmodule Lanternhall.Fixtures.Features.Personal do
  @moduledoc false
  @behaviour Lanternhall.Platform.Feature

  alias Lanternhall.Fixtures.Features.SearchWatch
  alias Lanternhall.Platform.Palette.Entry

  @impl true
  def id, do: :fixture_personal

  @impl true
  def kind, do: :personal

  @impl true
  def depends_on, do: [:fixture_core]

  @impl true
  def config_keys, do: [fixture_greeting: &greeting/1]

  @impl true
  def children(config) do
    [{Agent, fn -> config.feature_config.fixture_greeting end}]
  end

  @impl true
  def nav_pages do
    [
      %{
        label: "Fixture personal",
        path: "/fixtures/personal",
        position: 20,
        icon: "hero-exclamation-circle"
      }
    ]
  end

  @impl true
  def palette_entries do
    [
      %Entry{
        id: "greeting",
        label: "Fixture greeting",
        group: "Fixtures",
        action: {:event, :fixture_personal, "greet"}
      }
    ]
  end

  @impl true
  def palette_search(query) do
    SearchWatch.asked(id(), query)

    [
      %Entry{
        id: "lark",
        label: "Lark",
        group: "Fixture finds",
        action: {:event, :fixture_personal, "lark"}
      }
    ]
  end

  defp greeting(:error), do: {:error, "is required while :fixture_personal is enabled"}
  defp greeting({:ok, greeting}) when is_binary(greeting) and greeting != "", do: {:ok, greeting}

  defp greeting({:ok, greeting}),
    do: {:error, "must be a non-empty string, got #{inspect(greeting)}"}
end
