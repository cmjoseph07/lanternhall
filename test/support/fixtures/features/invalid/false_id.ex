defmodule Lanternhall.Fixtures.Features.Invalid.FalseId do
  @moduledoc false
  @behaviour Lanternhall.Platform.Feature

  @impl true
  def id, do: false

  @impl true
  def kind, do: :core

  @impl true
  def depends_on, do: []

  @impl true
  def config_keys, do: []
end
