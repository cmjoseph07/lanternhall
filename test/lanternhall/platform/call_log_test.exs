defmodule Lanternhall.Platform.CallLogTest do
  use Lanternhall.DataCase

  alias Lanternhall.Platform.CallLog
  alias Lanternhall.Platform.CallLog.Entry

  @now ~U[2026-03-04 05:06:07.891011Z]

  @call %{
    feature: "fixture_core",
    method: "GET",
    host: "api.fixture-core.test",
    path: "/items",
    status: 200,
    outcome: :ok,
    duration_ms: 12,
    request_bytes: 0,
    response_bytes: 34,
    origin: "oban:7"
  }

  describe "record/2" do
    test "writes one row with the call and the given time" do
      CallLog.record(@call, @now)

      assert [entry] = Repo.all(Entry)
      assert Map.take(entry, Map.keys(@call)) == @call
      assert entry.inserted_at == @now
    end

    test "takes a call that has no status and no origin" do
      CallLog.record(%{@call | status: nil, outcome: :blocked, origin: nil}, @now)

      assert [%Entry{status: nil, outcome: :blocked, origin: nil}] = Repo.all(Entry)
    end

    test "refuses a call that lacks any other field" do
      for field <- Map.keys(@call) -- [:status, :origin] do
        assert_raise Ecto.InvalidChangesetError, fn ->
          CallLog.record(Map.delete(@call, field), @now)
        end
      end

      assert Repo.all(Entry) == []
    end

    test "refuses an outcome outside ok, http_error, transport_error and blocked" do
      assert_raise Ecto.InvalidChangesetError, fn ->
        CallLog.record(%{@call | outcome: :maybe}, @now)
      end
    end
  end
end
