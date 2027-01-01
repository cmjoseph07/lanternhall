defmodule LanternhallWeb.Platform.Settings.CallLogLiveTest do
  use LanternhallWeb.ConnCase, async: false

  import Lanternhall.QueryBudget
  import Phoenix.LiveViewTest

  alias Lanternhall.Platform.CallLog
  alias Lanternhall.Platform.CallLog.Entry
  alias Lanternhall.Repo

  @winter ~U[2026-03-04 05:06:07.891011Z]
  @summer ~U[2026-07-01 12:00:00.000000Z]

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

  @blocked %{@call | host: "evil.test", status: nil, outcome: :blocked, origin: nil}

  defp record(changes \\ %{}, now \\ @winter), do: CallLog.record(Map.merge(@call, changes), now)

  defp open(conn, path \\ ~p"/settings/call-log") do
    {:ok, view, _html} = live(conn, path)
    view
  end

  defp row(entry), do: "#call-#{entry.id}"

  defp row_text(conn, entry) do
    conn
    |> get(~p"/settings/call-log")
    |> html_response(200)
    |> LazyHTML.from_document()
    |> LazyHTML.query(row(entry))
    |> LazyHTML.text()
    |> String.split()
    |> Enum.join(" ")
  end

  defp listed(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#call-log-rows > tr")
    |> Enum.flat_map(&LazyHTML.attribute(&1, "id"))
  end

  defp offered(view, select) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#{select} option")
    |> Enum.map(&{LazyHTML.text(&1), LazyHTML.attribute(&1, "value")})
  end

  defp chosen(view, select) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#{select} option[selected]")
    |> Enum.flat_map(&LazyHTML.attribute(&1, "value"))
  end

  defp choose(view, filter) do
    view
    |> form("#call-log-filter", Map.merge(%{host: "", outcome: ""}, filter))
    |> render_change()
  end

  describe "the page" do
    test "is titled Call log, in the document and in the top bar", %{conn: conn} do
      view = open(conn)

      assert page_title(view) == "Call log · Lanternhall"
      assert has_element?(view, "header h1", "Call log")
    end

    test "lists the calls newest first", %{conn: conn} do
      first = record()
      second = record()
      third = record()

      assert conn |> open() |> listed() == Enum.map([third, second, first], &"call-#{&1.id}")
    end

    test "shows each call with its time, method, host, path, feature, origin, status, duration and bytes",
         %{conn: conn} do
      entry = record(%{method: "POST", request_bytes: 1_234, response_bytes: 1_540_000})

      assert row_text(conn, entry) ==
               "2026-03-04 00:06:07 POST api.fixture-core.test/items fixture_core · oban:7 " <>
                 "200 12 ms 1.2 kB 1.5 MB"
    end

    test "names its columns in the order of their cells", %{conn: conn} do
      record()

      headings =
        conn
        |> open()
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#call-log thead th")
        |> Enum.map(&LazyHTML.text/1)

      assert headings == ["Time", "Call", "Outcome", "Took", "Sent", "Received"]
    end

    test "shows the time in the zone of the install, in winter and in summer", %{conn: conn} do
      winter = record(%{}, @winter)
      summer = record(%{}, @summer)
      view = open(conn)

      assert has_element?(
               view,
               ~s|#{row(winter)} time[datetime="2026-03-04T05:06:07.891011Z"]|,
               "2026-03-04 00:06:07"
             )

      assert has_element?(
               view,
               ~s|#{row(summer)} time[datetime="2026-07-01T12:00:00.000000Z"]|,
               "2026-07-01 08:00:00"
             )
    end

    test "shows a call with no origin without one", %{conn: conn} do
      entry = record(%{origin: nil})

      assert row_text(conn, entry) ==
               "2026-03-04 00:06:07 GET api.fixture-core.test/items fixture_core 200 12 ms 0 B 34 B"
    end

    test "names the outcome of a call that has no status, and never shows a zero for it",
         %{conn: conn} do
      blocked = record(@blocked)
      failed = record(%{status: nil, outcome: :transport_error})
      view = open(conn)

      assert has_element?(view, "#{row(blocked)} [data-outcome=blocked]", "Blocked")

      assert has_element?(
               view,
               "#{row(failed)} [data-outcome=transport_error]",
               "Transport error"
             )
    end

    test "marks the status of an HTTP error apart from the status of a call that went well",
         %{conn: conn} do
      well = record(%{status: 302})
      error = record(%{status: 404, outcome: :http_error})
      view = open(conn)

      assert has_element?(view, "#{row(well)} [data-outcome=ok]", "302")
      assert has_element?(view, "#{row(error)} [data-outcome=http_error]", "404")
    end

    test "shows bytes below 1,000 as they are, then in kB and in MB with one decimal",
         %{conn: conn} do
      small = record(%{request_bytes: 999, response_bytes: 1_000})
      large = record(%{request_bytes: 999_949, response_bytes: 999_950})

      assert row_text(conn, small) =~ "12 ms 999 B 1.0 kB"
      assert row_text(conn, large) =~ "12 ms 999.9 kB 1.0 MB"
    end

    test "says that there are no calls when the log is empty, and shows no table", %{conn: conn} do
      view = open(conn)

      assert has_element?(view, "#call-log-empty", "No outbound calls in the last 30 days.")
      refute has_element?(view, "#call-log-empty", "No call passes these filters.")
      refute has_element?(view, "#call-log")
      refute has_element?(view, "#call-log-clear")
    end

    test "shows the newest 200 calls of a longer log, and says so", %{conn: conn} do
      Repo.insert_all(Entry, List.duplicate(Map.put(@call, :inserted_at, @winter), 200))
      newest = record()
      view = open(conn)

      assert length(listed(view)) == 200
      assert hd(listed(view)) == "call-#{newest.id}"
      assert has_element?(view, "#call-log-limit", "Showing the newest 200 calls.")
    end

    test "says nothing about a limit for a log that it shows whole", %{conn: conn} do
      Repo.insert_all(Entry, List.duplicate(Map.put(@call, :inserted_at, @winter), 199))
      view = open(conn)

      assert length(listed(view)) == 199
      refute has_element?(view, "#call-log-limit")
    end
  end

  describe "the filters" do
    setup do
      {:ok,
       ok: record(),
       failed: record(%{status: 500, outcome: :http_error}),
       blocked: record(@blocked)}
    end

    test "offer every host of the log and every outcome", %{conn: conn} do
      view = open(conn)

      assert offered(view, "#call-log-filter-host") == [
               {"All hosts", [""]},
               {"api.fixture-core.test", ["api.fixture-core.test"]},
               {"evil.test", ["evil.test"]}
             ]

      assert offered(view, "#call-log-filter-outcome") == [
               {"All outcomes", [""]},
               {"OK", ["ok"]},
               {"HTTP error", ["http_error"]},
               {"Transport error", ["transport_error"]},
               {"Blocked", ["blocked"]}
             ]
    end

    test "are named by their labels", %{conn: conn} do
      view = open(conn)

      assert has_element?(view, "label[for=call-log-filter-host]", "Host")
      assert has_element?(view, "label[for=call-log-filter-outcome]", "Outcome")
    end

    test "start on all hosts and all outcomes", %{conn: conn} = context do
      view = open(conn)

      assert chosen(view, "#call-log-filter-host") == [""]
      assert chosen(view, "#call-log-filter-outcome") == [""]

      assert listed(view) ==
               Enum.map([context.blocked, context.failed, context.ok], &"call-#{&1.id}")
    end

    test "a host goes into the URL and keeps the calls to that host", %{conn: conn} = context do
      view = open(conn)

      choose(view, %{host: "evil.test"})

      assert_patch(view, ~p"/settings/call-log?host=evil.test")
      assert listed(view) == ["call-#{context.blocked.id}"]
      assert chosen(view, "#call-log-filter-host") == ["evil.test"]
    end

    test "an outcome goes into the URL and keeps the calls with that outcome",
         %{conn: conn} = context do
      view = open(conn)

      choose(view, %{outcome: "http_error"})

      assert_patch(view, ~p"/settings/call-log?outcome=http_error")
      assert listed(view) == ["call-#{context.failed.id}"]
      assert chosen(view, "#call-log-filter-outcome") == ["http_error"]
    end

    test "both go into the URL and keep the calls that pass both", %{conn: conn} = context do
      view = open(conn)

      choose(view, %{host: "api.fixture-core.test", outcome: "ok"})

      assert_patch(view, ~p"/settings/call-log?host=api.fixture-core.test&outcome=ok")
      assert listed(view) == ["call-#{context.ok.id}"]
    end

    test "all hosts and all outcomes again leave the URL with no parameter", %{conn: conn} do
      view = open(conn)

      choose(view, %{host: "evil.test", outcome: "blocked"})
      choose(view, %{})

      assert_patch(view, ~p"/settings/call-log?host=evil.test&outcome=blocked")
      assert_patch(view, ~p"/settings/call-log")
      assert length(listed(view)) == 3
    end

    test "a URL with filters opens with them chosen, as after back navigation or a reload",
         %{conn: conn} = context do
      view = open(conn, ~p"/settings/call-log?host=evil.test&outcome=blocked")

      assert chosen(view, "#call-log-filter-host") == ["evil.test"]
      assert chosen(view, "#call-log-filter-outcome") == ["blocked"]
      assert listed(view) == ["call-#{context.blocked.id}"]
    end

    test "a patch to another URL, as back navigation makes, changes the filters with it",
         %{conn: conn} = context do
      view = open(conn, ~p"/settings/call-log?outcome=blocked")

      render_patch(view, ~p"/settings/call-log?host=api.fixture-core.test")

      assert chosen(view, "#call-log-filter-host") == ["api.fixture-core.test"]
      assert chosen(view, "#call-log-filter-outcome") == [""]
      assert listed(view) == Enum.map([context.failed, context.ok], &"call-#{&1.id}")
    end

    test "say so when no call passes them, and offer to clear them", %{conn: conn} do
      view = open(conn, ~p"/settings/call-log?host=evil.test&outcome=ok")

      assert has_element?(view, "#call-log-empty", "No call passes these filters.")
      refute has_element?(view, "#call-log-empty", "No outbound calls in the last 30 days.")
      refute has_element?(view, "#call-log")

      view |> element("#call-log-clear") |> render_click()

      assert_patch(view, ~p"/settings/call-log")
      assert length(listed(view)) == 3
    end

    test "list a host that the URL names and the log does not hold, chosen and with no call",
         %{conn: conn} do
      view = open(conn, ~p"/settings/call-log?host=gone.test")

      assert offered(view, "#call-log-filter-host") == [
               {"All hosts", [""]},
               {"api.fixture-core.test", ["api.fixture-core.test"]},
               {"evil.test", ["evil.test"]},
               {"gone.test", ["gone.test"]}
             ]

      assert chosen(view, "#call-log-filter-host") == ["gone.test"]
      assert has_element?(view, "#call-log-empty", "No call passes these filters.")
    end

    test "ignore an outcome that no call can have, and a parameter that is no text",
         %{conn: conn} do
      view = open(conn, "/settings/call-log?outcome=maybe&host[]=evil.test")

      assert chosen(view, "#call-log-filter-host") == [""]
      assert chosen(view, "#call-log-filter-outcome") == [""]
      assert length(listed(view)) == 3
    end

    test "count the limit of 200 after they apply", %{conn: conn} = context do
      Repo.insert_all(Entry, List.duplicate(Map.put(@call, :inserted_at, @winter), 200))
      view = open(conn, ~p"/settings/call-log?outcome=blocked")

      assert listed(view) == ["call-#{context.blocked.id}"]
      refute has_element?(view, "#call-log-limit")
    end
  end

  describe "the query budget" do
    setup do
      for _ <- 1..30, do: record()
      for _ <- 1..30, do: record(@blocked)
      :ok
    end

    test "is 2 queries for the page as a document and 2 for its live mount, whatever the log holds",
         %{conn: conn} do
      conn = assert_max_queries(2, fn -> get(conn, ~p"/settings/call-log") end)

      {:ok, view, _html} = assert_max_queries(2, fn -> live(conn) end)

      assert length(listed(view)) == 60
    end

    test "is 2 queries for a change of a filter", %{conn: conn} do
      view = open(conn)

      assert_max_queries(2, fn -> choose(view, %{host: "evil.test", outcome: "blocked"}) end)

      assert length(listed(view)) == 30
    end

    test "is no query for the filters that the URL has already, which a reconnect sends again",
         %{conn: conn} do
      for {path, filter} <- [
            {~p"/settings/call-log", %{}},
            {~p"/settings/call-log?host=evil.test&outcome=blocked",
             %{host: "evil.test", outcome: "blocked"}}
          ] do
        view = open(conn, path)

        assert_max_queries(0, fn -> choose(view, filter) end)
      end
    end

    test "is 2 queries for a patch to another URL", %{conn: conn} do
      view = open(conn)

      assert_max_queries(2, fn -> render_patch(view, ~p"/settings/call-log?outcome=ok") end)

      assert length(listed(view)) == 30
    end
  end

  describe "the nav" do
    test "marks Settings as current and Call log as the page, under Settings", %{conn: conn} do
      view = open(conn)

      assert has_element?(view, ~s|#nav > ul > li > a[href="/settings"][aria-current=true]|)

      assert has_element?(
               view,
               ~s|#settings-nav a[href="/settings/call-log"][aria-current=page]|,
               "Call log"
             )

      refute has_element?(view, ~s|#settings-nav a[href="/settings"][aria-current]|)
    end

    test "keeps its marks when the URL carries filters", %{conn: conn} do
      view = open(conn, ~p"/settings/call-log?outcome=blocked")

      assert has_element?(view, ~s|#settings-nav a[href="/settings/call-log"][aria-current=page]|)
    end
  end
end
