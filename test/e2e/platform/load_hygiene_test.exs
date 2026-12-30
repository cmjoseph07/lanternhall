defmodule LanternhallWeb.E2E.Platform.LoadHygieneTest do
  use LanternhallWeb.E2ECase

  alias PhoenixTest.Playwright
  alias PlaywrightEx.BrowserContext

  @viewports [{1024, 768}, {1920, 1080}]
  @bar_height 48
  @nav_width 176

  @layout """
  (() => {
    const box = (element) => {
      const { left, top, right, bottom } = element.getBoundingClientRect();
      return [left, top, right, bottom];
    };
    const pinned = Array.from(document.querySelectorAll("body *")).filter((element) => {
      const { width, height } = element.getBoundingClientRect();
      return (
        ["fixed", "sticky"].includes(getComputedStyle(element).position) &&
        width > 0 &&
        height > 0 &&
        element.checkVisibility()
      );
    });
    return {
      pinned: pinned.map((element) => [element.id || element.localName, box(element)]),
      main: box(document.querySelector("main")),
      page_width: document.documentElement.scrollWidth
    };
  })()
  """

  @in_view """
  (id) => {
    const element = document.getElementById(id);
    const { left, top, right, bottom } = element.getBoundingClientRect();
    const on_top = document.elementFromPoint((left + right) / 2, (top + bottom) / 2);
    return { box: [left, top, right, bottom], covered_by: on_top === element ? null : on_top?.localName };
  }
  """

  setup %{conn: conn} do
    :ok = PlaywrightEx.subscribe(conn.page_id)

    {:ok, _} =
      BrowserContext.update_subscription(conn.context_id,
        event: :request,
        timeout: Playwright.Config.global(:timeout)
      )

    :ok
  end

  test "the first load asks for the page, its stylesheet, its script and one socket, each once, and for no image",
       %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> Playwright.evaluate("0")

    assert requests_so_far() == [
             {"GET", "/", "document"},
             {"GET", "/assets/css/app.css", "stylesheet"},
             {"GET", "/assets/js/app.js", "script"},
             {"GET", "/live/websocket", "websocket"}
           ]
  end

  for {width, height} <- @viewports do
    @tag browser_context_opts: [viewport: %{width: width, height: height}]
    test "at #{width}x#{height} a page shorter than the window does not scroll", %{conn: conn} do
      conn
      |> visit(~p"/fixtures/core")
      |> assert_has("[data-phx-main].phx-connected")
      |> Playwright.evaluate(
        "[document.documentElement.scrollWidth, document.documentElement.scrollHeight]",
        &assert(&1 == [unquote(width), unquote(height)])
      )
    end

    for path <- ["/", "/settings", "/fixtures/core/fields"] do
      @tag browser_context_opts: [viewport: %{width: width, height: height}]
      test "#{path} at #{width}x#{height} pins the top bar and the nav, clear of each other and of the content",
           %{conn: conn} do
        conn
        |> visit(unquote(path))
        |> assert_has("[data-phx-main].phx-connected")
        |> Playwright.evaluate(@layout, fn layout ->
          assert layout["pinned"] == [
                   ["header", [0, 0, unquote(width), @bar_height]],
                   ["nav", [0, @bar_height, @nav_width, unquote(height)]]
                 ]

          assert [@nav_width, @bar_height, unquote(width), _bottom] = layout["main"]
          assert layout["page_width"] == unquote(width)
        end)
      end
    end

    @tag browser_context_opts: [viewport: %{width: width, height: height}]
    test "at #{width}x#{height} the end of a long page is in view with nothing pinned over it",
         %{conn: conn} do
      conn
      |> visit(~p"/fixtures/core/fields")
      |> assert_has("[data-phx-main].phx-connected")
      |> Playwright.evaluate("window.scrollTo(0, document.documentElement.scrollHeight)")
      |> Playwright.evaluate("window.scrollY", &assert(&1 > @bar_height))
      |> Playwright.evaluate("(#{@in_view})('fixture-last-link')", fn link ->
        assert %{"box" => [left, top, _right, bottom], "covered_by" => nil} = link
        assert left >= @nav_width
        assert top >= @bar_height
        assert bottom <= unquote(height)
      end)
      |> Playwright.evaluate(@layout, fn layout ->
        assert layout["pinned"] == [
                 ["header", [0, 0, unquote(width), @bar_height]],
                 ["nav", [0, @bar_height, @nav_width, unquote(height)]]
               ]
      end)
    end

    @tag browser_context_opts: [viewport: %{width: width, height: height}]
    test "at #{width}x#{height} a jump to a field scrolled under the top bar lands below the bar",
         %{conn: conn} do
      conn
      |> visit(~p"/fixtures/core/fields")
      |> assert_has("[data-phx-main].phx-connected")
      |> Playwright.evaluate("window.scrollTo(0, document.documentElement.scrollHeight)")
      |> Playwright.evaluate("(#{@in_view})('fixture-input').box[1]", &assert(&1 < 0))
      |> Playwright.click("#fixture-last-link")
      |> Playwright.evaluate("(#{@in_view})('fixture-input')", fn field ->
        assert %{"box" => [_left, top, _right, _bottom], "covered_by" => nil} = field
        assert top >= @bar_height
      end)
    end
  end

  defp requests_so_far(requests \\ []) do
    receive do
      {:playwright_msg, %{method: :__create__, params: %{type: type, initializer: initializer}}}
      when type in ["Request", "WebSocket"] ->
        requests_so_far([request(type, string_keys(initializer)) | requests])

      {:playwright_msg, _other} ->
        requests_so_far(requests)
    after
      0 -> Enum.reverse(requests)
    end
  end

  defp request("Request", %{"method" => method, "url" => url, "resource_type" => type}),
    do: {method, URI.parse(url).path, type}

  defp request("WebSocket", %{"url" => url}), do: {"GET", URI.parse(url).path, "websocket"}

  defp string_keys(map), do: Map.new(map, fn {key, value} -> {to_string(key), value} end)
end
