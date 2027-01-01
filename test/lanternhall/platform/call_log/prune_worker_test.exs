defmodule Lanternhall.Platform.CallLog.PruneWorkerTest do
  use Lanternhall.DataCase

  alias Lanternhall.Fixtures.Calls
  alias Lanternhall.Platform.CallLog
  alias Lanternhall.Platform.CallLog.{Entry, PruneWorker}

  test "the job deletes the calls that are older than 30 days when it runs, over 1,000 of them" do
    now = DateTime.utc_now()
    Calls.insert(Calls.example(), 1_001, DateTime.add(now, -31, :day))
    recent = CallLog.record(Calls.example(), DateTime.add(now, -29, :day))

    {:ok, _job} = Oban.insert(PruneWorker.new(%{}))

    assert %{success: 1, failure: 0} = Oban.drain_queue(queue: :default)
    assert Repo.all(Entry) == [recent]
  end
end
