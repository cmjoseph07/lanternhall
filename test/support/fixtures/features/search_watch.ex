defmodule Lanternhall.Fixtures.Features.SearchWatch do
  @moduledoc false

  alias Lanternhall.Platform.Feature

  @spec start() :: true
  def start, do: Process.register(self(), __MODULE__)

  @spec asked(Feature.id(), String.t()) :: :ok
  def asked(feature, query) do
    case Process.whereis(__MODULE__) do
      nil ->
        :ok

      watcher ->
        send(watcher, {:asked, feature, query})
        :ok
    end
  end
end
