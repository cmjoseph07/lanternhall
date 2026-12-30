defmodule Lanternhall.Fixtures.Features.Invalid.NavPagesFromProcess do
  @moduledoc false
  @behaviour Lanternhall.Platform.Feature

  @impl true
  def id, do: :fixture_nav_pages_from_process

  @impl true
  def kind, do: :core

  @impl true
  def depends_on, do: []

  @impl true
  def config_keys, do: []

  @impl true
  def nav_pages, do: Process.get(__MODULE__)
end
