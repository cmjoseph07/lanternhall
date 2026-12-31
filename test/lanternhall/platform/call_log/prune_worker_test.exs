defmodule Lanternhall.Platform.CallLog.PruneWorkerTest do
  use Lanternhall.DataCase

  alias Lanternhall.Platform.CallLog
  alias Lanternhall.Platform.CallLog.{Entry, PruneWorker}

  @call %{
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

  test "the job deletes the calls that are older than 30 days when it runs, over 1,000 of them" do
    now = DateTime.utc_now()
    old = DateTime.add(now, -31, :day)
    Repo.insert_all(Entry, List.duplicate(Map.put(@call, :inserted_at, old), 1_001))
    recent = CallLog.record(@call, DateTime.add(now, -29, :day))

    {:ok, _job} = Oban.insert(PruneWorker.new(%{}))

    assert %{success: 1, failure: 0} = Oban.drain_queue(queue: :default)
    assert Repo.all(Entry) == [recent]
  end
end
