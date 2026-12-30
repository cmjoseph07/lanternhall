defmodule Lanternhall.Platform.PlatformFeature do
  @moduledoc false
  @behaviour Lanternhall.Platform.Feature

  @impl true
  def id, do: :platform

  @impl true
  def kind, do: :core

  @impl true
  def depends_on, do: []

  @impl true
  def config_keys, do: []

  @impl true
  def nav_pages do
    [
      %{label: "Landing", path: "/", position: 10, icon: "hero-home"},
      %{label: "Settings", path: "/settings", position: 1000, icon: "hero-cog-6-tooth"}
    ]
  end
end
