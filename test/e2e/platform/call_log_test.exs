defmodule LanternhallWeb.E2E.Platform.CallLogTest do
  use LanternhallWeb.E2ECase

  alias Lanternhall.Fixtures.Calls
  alias Lanternhall.Platform.CallLog
  alias Lanternhall.Platform.HTTP
  alias PhoenixTest.Playwright

  @call Calls.example()

  defp open(conn, path) do
    conn
    |> visit(path)
    |> assert_has("[data-phx-main].phx-connected")
  end

  defp make_calls(_context) do
    Req.Test.stub(HTTP, &Req.Test.json(&1, %{items: 2}))

    {:ok, _response} =
      HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items?token=fixture-secret")

    {:error, _blocked} = HTTP.request(:fixture_core, url: "https://worse.test/take")
    {:error, _blocked} = HTTP.request(:fixture_core, url: "https://evil.test/steal")

    :ok
  end

  defp assert_chosen(conn, host, outcome) do
    Playwright.evaluate(
      conn,
      ~s|["host", "outcome"].map((name) => document.getElementById(`call-log-filter-${name}`).value)|,
      &assert(&1 == [host, outcome])
    )
  end

  defp assert_focus(conn, id),
    do: Playwright.evaluate(conn, "document.activeElement.id", &assert(&1 == id))

  describe "the Call log" do
    setup :make_calls

    test "is reached from the palette and shows a call that the app made, with no query string",
         %{conn: conn} do
      conn
      |> open(~p"/")
      |> open_palette()
      |> type_into_focus("call")
      |> Playwright.press("body", "Enter")
      |> assert_path(~p"/settings/call-log")
      |> assert_has("#call-log-rows tr", count: 3)
      |> assert_has("#call-log-rows tr:last-child", text: "api.fixture-core.test/items")
      |> assert_has("#call-log-rows tr:last-child [data-outcome=ok]", text: "200")
      |> assert_has("#call-log-rows tr:first-child", text: "evil.test/steal")
      |> assert_has("#call-log-rows tr:first-child [data-outcome=blocked]", text: "Blocked")
      |> refute_has("main", text: "fixture-secret")
      |> refute_has("main", text: "token")
    end

    test "marks Settings in the nav and lists Call log under it as the current page",
         %{conn: conn} do
      conn
      |> open(~p"/settings/call-log")
      |> assert_has(~s|#nav > ul > li > a[href="/settings"][aria-current=true]|)
      |> assert_has(~s|#settings-nav a[href="/settings/call-log"][aria-current=page]|)
      |> Playwright.evaluate(
        ~s|["/settings", "/"].map((path) => getComputedStyle(document.querySelector(`#nav > ul > li > a[href="${path}"]`)).backgroundColor)|,
        fn [settings, landing] -> refute settings == landing end
      )
    end

    test "a filter chosen by keyboard goes into the URL, and browser back takes it out of the URL, the field and the rows",
         %{conn: conn} do
      conn
      |> open(~p"/settings/call-log")
      |> Playwright.press("#call-log-filter-outcome", "b")
      |> assert_path(~p"/settings/call-log", query_params: %{outcome: "blocked"})
      |> assert_has("#call-log-rows tr", count: 2)
      |> assert_chosen("", "blocked")
      |> Playwright.press("#call-log-filter-host", "e")
      |> assert_path(~p"/settings/call-log",
        query_params: %{host: "evil.test", outcome: "blocked"}
      )
      |> assert_has("#call-log-rows tr", count: 1)
      |> assert_has("#call-log-rows tr", text: "evil.test/steal")
      |> assert_chosen("evil.test", "blocked")
      |> assert_focus("call-log-filter-host")
      |> Playwright.evaluate("history.back()")
      |> assert_path(~p"/settings/call-log", query_params: %{outcome: "blocked"})
      |> assert_has("#call-log-rows tr", count: 2)
      |> assert_chosen("", "blocked")
      |> assert_focus("call-log-filter-host")
      |> Playwright.evaluate("history.back()")
      |> assert_path(~p"/settings/call-log", query_params: %{})
      |> assert_has("#call-log-rows tr", count: 3)
      |> assert_chosen("", "")
    end

    test "offers a host that was called after the page was opened, under its own name",
         %{conn: conn} do
      conn = open(conn, ~p"/settings/call-log")
      {:error, _blocked} = HTTP.request(:fixture_core, url: "https://another.test/take")

      conn
      |> Playwright.press("#call-log-filter-outcome", "b")
      |> assert_has("#call-log-rows tr:first-child", text: "another.test/take")
      |> Playwright.press("#call-log-filter-host", "a")
      |> assert_path(~p"/settings/call-log",
        query_params: %{host: "another.test", outcome: "blocked"}
      )
      |> assert_has("#call-log-rows tr", count: 1)
    end

    test "gives every outcome but ok a background that marks it", %{conn: conn} do
      for {status, outcome} <- [{500, :http_error}, {nil, :transport_error}] do
        CallLog.record(%{@call | status: status, outcome: outcome}, DateTime.utc_now())
      end

      conn
      |> open(~p"/settings/call-log")
      |> assert_has("#call-log-rows tr", count: 5)
      |> Playwright.evaluate(
        ~s|["ok", "http_error", "transport_error", "blocked"].map((outcome) => getComputedStyle(document.querySelector(`#call-log-rows [data-outcome=${outcome}]`)).backgroundColor)|,
        fn [ok | marked] ->
          assert ok == "rgba(0, 0, 0, 0)"
          refute ok in marked
        end
      )
    end
  end

  describe "the Call log after the page reconnects" do
    setup :make_calls

    defp disconnect(conn) do
      conn
      |> Playwright.evaluate("void window.liveSocket.disconnect()")
      |> assert_has("[data-phx-main].phx-client-error")
    end

    defp connect(conn) do
      conn
      |> Playwright.evaluate("void window.liveSocket.connect()")
      |> assert_has("[data-phx-main].phx-connected")
    end

    test "adds no step to the history: back leaves a filter chosen after it, then the page",
         %{conn: conn} do
      conn
      |> open(~p"/settings")
      |> Playwright.click(~s|#settings-nav a[href="/settings/call-log"]|)
      |> assert_path(~p"/settings/call-log")
      |> assert_has("#call-log-rows tr", count: 3)
      |> disconnect()
      |> connect()
      |> Playwright.press("#call-log-filter-outcome", "b")
      |> assert_path(~p"/settings/call-log", query_params: %{outcome: "blocked"})
      |> assert_has("#call-log-rows tr", count: 2)
      |> Playwright.evaluate("history.back()")
      |> assert_path(~p"/settings/call-log", query_params: %{})
      |> assert_has("#call-log-rows tr", count: 3)
      |> assert_chosen("", "")
      |> Playwright.evaluate("history.back()")
      |> assert_path(~p"/settings")
    end

    test "applies a filter that was chosen while it was disconnected", %{conn: conn} do
      conn
      |> open(~p"/settings/call-log")
      |> disconnect()
      |> Playwright.press("#call-log-filter-outcome", "b")
      |> connect()
      |> assert_path(~p"/settings/call-log", query_params: %{outcome: "blocked"})
      |> assert_has("#call-log-rows tr", count: 2)
      |> assert_chosen("", "blocked")
    end
  end

  describe "the layout of the Call log" do
    @long_call %{
      @call
      | host: "api.example.test",
        path: "/" <> String.duplicate("a/path/with/no/place/that/a/browser/breaks/a/line/at/", 4)
    }

    @boxes """
    (() => {
      const [method, host] = document.querySelectorAll("#call-log-rows tr td:nth-child(2) span");
      const table = document.getElementById("call-log").getBoundingClientRect();
      return {
        table_width: table.width,
        table_right: table.right,
        page_width: document.documentElement.scrollWidth,
        method_top: method.getBoundingClientRect().top,
        host_top: host.getBoundingClientRect().top,
        call_height: host.parentElement.getBoundingClientRect().height
      };
    })()
    """

    for {width, height, least} <- [{1024, 768, 760}, {1920, 1080, 1100}] do
      @tag browser_context_opts: [viewport: %{width: width, height: height}]
      test "at #{width} px the table is #{least} px wide or more, stays in the window, and a long path starts on the line of its method",
           %{conn: conn} do
        CallLog.record(@long_call, DateTime.utc_now())

        conn
        |> open(~p"/settings/call-log")
        |> assert_has("#call-log-rows tr", count: 1)
        |> Playwright.evaluate(@boxes, fn boxes ->
          assert boxes["table_width"] >= unquote(least)
          assert boxes["table_right"] <= unquote(width)
          assert boxes["page_width"] == unquote(width)
          assert boxes["call_height"] > 20
          assert boxes["method_top"] == boxes["host_top"]
        end)
      end
    end

    for width <- [1024, 1280, 1920] do
      @tag browser_context_opts: [viewport: %{width: width, height: 768}]
      test "at #{width} px a host of 253 characters leaves the page as wide as the window",
           %{conn: conn} do
        CallLog.record(%{@call | host: String.duplicate("a", 253)}, DateTime.utc_now())

        conn
        |> open(~p"/settings/call-log")
        |> assert_has("#call-log-rows tr", count: 1)
        |> Playwright.evaluate(
          "document.documentElement.scrollWidth",
          &assert(&1 == unquote(width))
        )
      end
    end
  end

  describe "the empty Call log" do
    test "says that there are no calls", %{conn: conn} do
      conn
      |> open(~p"/settings/call-log")
      |> assert_has("#call-log-empty", text: "No outbound calls in the last 30 days.")
      |> refute_has("#call-log")
    end
  end
end
