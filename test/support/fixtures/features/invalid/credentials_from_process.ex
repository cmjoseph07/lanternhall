defmodule Lanternhall.Fixtures.Features.Invalid.CredentialsFromProcess do
  @moduledoc false
  @behaviour Lanternhall.Platform.Feature

  @impl true
  def id, do: :fixture_credentials_from_process

  @impl true
  def kind, do: :core

  @impl true
  def depends_on, do: []

  @impl true
  def config_keys, do: []

  @impl true
  def credentials, do: Process.get(__MODULE__)
end
