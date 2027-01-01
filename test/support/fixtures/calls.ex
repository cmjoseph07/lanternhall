defmodule Lanternhall.Fixtures.Calls do
  @moduledoc false

  alias Lanternhall.Platform.CallLog.Entry
  alias Lanternhall.Repo

  def example do
    %{
      feature: "fixture_core",
      method: "GET",
      host: "api.fixture-core.test",
      path: "/items",
      status: 200,
      outcome: :ok,
      duration_ms: 12,
      request_bytes: 0,
      response_bytes: 34
    }
  end

  def insert(call, count, inserted_at) do
    row = Map.put(call, :inserted_at, inserted_at)

    Repo.insert_all(Entry, List.duplicate(row, count))
  end
end
