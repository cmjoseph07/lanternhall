defmodule Lanternhall.Platform.CallLogTest do
  use Lanternhall.DataCase

  alias Lanternhall.Fixtures.Calls
  alias Lanternhall.Platform.CallLog
  alias Lanternhall.Platform.CallLog.Entry

  @now ~U[2026-03-04 05:06:07.891011Z]

  @call Map.put(Calls.example(), :origin, "oban:7")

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

    test "stores every text of a call as valid UTF-8" do
      CallLog.record(
        %{
          @call
          | feature: "fixture\xE9",
            method: "GET\xE9",
            host: "evil\xE9.test",
            path: "/caf\xE9",
            origin: "oban:\xE9"
        },
        @now
      )

      assert [
               %Entry{
                 feature: "fixture\uFFFD",
                 method: "GET\uFFFD",
                 host: "evil\uFFFD.test",
                 path: "/caf\uFFFD",
                 origin: "oban:\uFFFD"
               }
             ] = Repo.all(Entry)
    end

    test "keeps the first 2,000 bytes of every text, and no half of a character" do
      fields = [:feature, :method, :host, :path, :origin]

      for {text, bytes} <- [
            {String.duplicate("a", 2_000), 2_000},
            {String.duplicate("a", 2_001), 2_000},
            {"a" <> String.duplicate("\u0301", 1_000), 1_999},
            {"a" <> String.duplicate("é", 1_000), 1_999}
          ] do
        call = Map.merge(@call, Map.new(fields, &{&1, text}))
        entry = Repo.reload!(CallLog.record(call, @now))

        for field <- fields do
          assert {field, Map.fetch!(entry, field)} == {field, binary_part(text, 0, bytes)}
        end
      end
    end

    test "repairs a text before it cuts it" do
      path = "\xE9" <> String.duplicate("a", 2_000)
      entry = Repo.reload!(CallLog.record(%{@call | path: path}, @now))

      assert entry.path == "\uFFFD" <> String.duplicate("a", 1_997)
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

  describe "list/2" do
    test "lists the calls newest first" do
      first = CallLog.record(@call, @now)
      second = CallLog.record(@call, DateTime.add(@now, 1, :second))
      third = CallLog.record(@call, DateTime.add(@now, 2, :second))

      assert CallLog.list([], 10) == [third, second, first]
    end

    test "takes the last call written as the newest, whatever its clock said" do
      first = CallLog.record(@call, @now)
      after_clock_went_back = CallLog.record(@call, DateTime.add(@now, -1, :hour))

      assert CallLog.list([], 10) == [after_clock_went_back, first]
    end

    test "keeps the calls of one host, the port included" do
      CallLog.record(@call, @now)
      on_port = CallLog.record(%{@call | host: "api.fixture-core.test:8443"}, @now)

      assert CallLog.list([host: "api.fixture-core.test:8443"], 10) == [on_port]
    end

    test "keeps the calls of one outcome" do
      CallLog.record(@call, @now)
      blocked = CallLog.record(%{@call | status: nil, outcome: :blocked}, @now)

      assert CallLog.list([outcome: :blocked], 10) == [blocked]
    end

    test "keeps the calls that pass both filters" do
      CallLog.record(@call, @now)
      CallLog.record(%{@call | host: "evil.test"}, @now)
      CallLog.record(%{@call | status: nil, outcome: :blocked}, @now)
      both = CallLog.record(%{@call | host: "evil.test", status: nil, outcome: :blocked}, @now)

      assert CallLog.list([host: "evil.test", outcome: :blocked], 10) == [both]
    end

    test "lists no more calls than the limit, and those are the newest" do
      [_oldest, middle, newest] = for _ <- 1..3, do: CallLog.record(@call, @now)

      assert CallLog.list([], 2) == [newest, middle]
    end

    test "counts the limit after the filters" do
      match = CallLog.record(%{@call | host: "evil.test"}, @now)
      for _ <- 1..2, do: CallLog.record(@call, @now)

      assert CallLog.list([host: "evil.test"], 2) == [match]
    end
  end

  describe "hosts/0" do
    test "lists each host of the log once, in alphabetical order" do
      for host <- ["b.test", "a.test:8443", "b.test", "a.test"] do
        CallLog.record(%{@call | host: host}, @now)
      end

      assert CallLog.hosts() == ["a.test", "a.test:8443", "b.test"]
    end

    test "is empty for an empty log" do
      assert CallLog.hosts() == []
    end
  end

  describe "prune/1" do
    @cutoff DateTime.add(@now, -30, :day)

    test "deletes the calls older than 30 days and keeps the others" do
      for days <- [31, 45, 400], do: CallLog.record(@call, DateTime.add(@now, -days, :day))
      blocked = %{@call | status: nil, outcome: :blocked, origin: nil}
      CallLog.record(blocked, DateTime.add(@now, -31, :day))
      recent = for days <- [29, 1, 0], do: CallLog.record(@call, DateTime.add(@now, -days, :day))

      assert CallLog.prune(@now) == :ok
      assert Entry |> Repo.all() |> Enum.sort_by(& &1.id) == recent
    end

    test "keeps a call of exactly 30 days and deletes one a microsecond older" do
      CallLog.record(@call, DateTime.add(@cutoff, -1, :microsecond))
      on_the_limit = CallLog.record(@call, @cutoff)

      assert CallLog.prune(@now) == :ok
      assert Repo.all(Entry) == [on_the_limit]
    end

    test "deletes nothing from a log with no old call" do
      recent = CallLog.record(@call, @now)

      assert CallLog.prune(@now) == :ok
      assert Repo.all(Entry) == [recent]
    end

    test "deletes at most 1,000 calls in one statement, and each statement is its own transaction" do
      Calls.insert(@call, 2_001, DateTime.add(@cutoff, -1, :day))
      recent = CallLog.record(@call, @now)

      {:ok, statements} = statements(fn -> CallLog.prune(@now) end)

      assert [{"DELETE" <> _, 1_000}, {"DELETE" <> _, 1_000}, {"DELETE" <> _, 1}] = statements
      assert Repo.all(Entry) == [recent]
    end

    test "looks once more after a full chunk, and stops when that finds nothing" do
      Calls.insert(@call, 1_000, DateTime.add(@cutoff, -1, :day))

      {:ok, statements} = statements(fn -> CallLog.prune(@now) end)

      assert [{"DELETE" <> _, 1_000}, {"DELETE" <> _, 0}] = statements
      assert Repo.all(Entry) == []
    end
  end

  defp statements(fun) do
    test = self()
    handler = {__MODULE__, make_ref()}

    :telemetry.attach(
      handler,
      [:lanternhall, :repo, :query],
      fn _event, _measurements, %{query: query, result: {:ok, result}}, _config ->
        if self() == test, do: send(test, {handler, query, result.num_rows})
      end,
      nil
    )

    result = fun.()
    :telemetry.detach(handler)

    {result, received(handler)}
  end

  defp received(handler) do
    receive do
      {^handler, query, rows} -> [{query, rows} | received(handler)]
    after
      0 -> []
    end
  end
end
