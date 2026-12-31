defmodule LanternhallWeb.E2E.Platform.ThemeTest do
  # The browser context emulates `prefers-color-scheme: light` (Playwright's default),
  # so a dark first visit proves the default is dark rather than the system's choice.
  use LanternhallWeb.E2ECase

  alias PhoenixTest.Playwright

  @dark "lanternhall-dark"
  @light "lanternhall-light"

  # Runs before the page's own scripts on every load: logs each `data-theme` the
  # root element takes, and what the root looks like in the first frame, which the
  # browser renders right after `requestAnimationFrame` callbacks run. That frame can
  # come after the `load` event `visit` returns on, so `__firstFrame` is a promise
  # and reading it waits for the frame.
  @record_theme_frames """
  window.__themeLog = [];
  new MutationObserver((records) => {
    for (const record of records) {
      if (record.target === document.documentElement) {
        window.__themeLog.push(record.target.getAttribute("data-theme"));
      }
    }
  }).observe(document, { subtree: true, attributes: true, attributeFilter: ["data-theme"] });
  window.__look = () => {
    const probe = document.createElement("div");
    probe.style.color = document.querySelector("meta[name=theme-color]")?.content;
    return {
      theme: document.documentElement.getAttribute("data-theme"),
      background: getComputedStyle(document.documentElement).backgroundColor,
      titleBar: probe.style.color
    };
  };
  window.__firstFrame = new Promise((resolve) => {
    requestAnimationFrame(() => resolve(window.__look()));
  });
  """

  @background %{@dark => "rgb(18, 18, 34)", @light => "rgb(255, 255, 255)"}

  setup %{conn: conn} do
    add_init_script(conn, @record_theme_frames)
    :ok
  end

  test "first visit renders dark from the first frame", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_first_frame(@dark)
    |> assert_has("[data-phx-main].phx-connected")
    |> assert_pressed("dark")
  end

  test "an unknown stored theme renders dark from the first frame", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> Playwright.evaluate(~s|localStorage.setItem("phx:theme", "sepia")|)
    |> visit(~p"/")
    |> assert_first_frame(@dark)
    |> assert_has("[data-phx-main].phx-connected")
    |> assert_pressed("dark")
  end

  test "a light choice survives reload with no dark frame, and dark survives with no light frame",
       %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> choose_theme("light")
    |> assert_has("html[data-theme=#{@light}]")
    |> assert_pressed("light")
    |> visit(~p"/")
    |> assert_first_frame(@light)
    |> assert_has("[data-phx-main].phx-connected")
    |> assert_pressed("light")
    |> choose_theme("dark")
    |> assert_has("html[data-theme=#{@dark}]")
    |> visit(~p"/")
    |> assert_first_frame(@dark)
  end

  test "the palette switches to light, which survives reload with no dark frame, and back to dark",
       %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> open_palette()
    |> type_into_focus("light")
    |> Playwright.press("body", "Enter")
    |> assert_has("html[data-theme=#{@light}]")
    |> refute_has("#palette-dialog")
    |> assert_pressed("light")
    |> visit(~p"/")
    |> assert_first_frame(@light)
    |> assert_has("[data-phx-main].phx-connected")
    |> assert_pressed("light")
    |> open_palette()
    |> type_into_focus("dark")
    |> Playwright.press("body", "Enter")
    |> assert_has("html[data-theme=#{@dark}]")
    |> assert_pressed("dark")
    |> visit(~p"/")
    |> assert_first_frame(@dark)
  end

  test "the palette's system entry follows the operating system's color scheme",
       %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> open_palette()
    |> type_into_focus("system")
    |> Playwright.press("body", "Enter")
    |> assert_has("html[data-theme=#{@light}]")
    |> assert_pressed("system")
  end

  test "system follows the operating system's color scheme and survives reload",
       %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> choose_theme("system")
    |> assert_has("html[data-theme=#{@light}]")
    |> visit(~p"/")
    |> assert_first_frame(@light)
    |> assert_has("[data-phx-main].phx-connected")
    |> assert_pressed("system")
  end

  test "system follows a live change of the operating system's color scheme", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> choose_theme("system")
    |> assert_has("html[data-theme=#{@light}]")
    |> emulate_color_scheme("dark")
    |> assert_has("html[data-theme=#{@dark}]")
    |> assert_pressed("system")
    |> emulate_color_scheme("light")
    |> assert_has("html[data-theme=#{@light}]")
  end

  test "system with a dark operating system renders dark from the first frame", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> choose_theme("system")
    |> emulate_color_scheme("dark")
    |> visit(~p"/")
    |> assert_first_frame(@dark)
    |> assert_has("[data-phx-main].phx-connected")
    |> assert_pressed("system")
  end

  test "an installed window's title bar takes the page's background as the theme changes",
       %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> choose_theme("light")
    |> assert_has("html[data-theme=#{@light}]")
    |> Playwright.evaluate("window.__look()", &assert_look(&1, @light))
    |> choose_theme("dark")
    |> assert_has("html[data-theme=#{@dark}]")
    |> Playwright.evaluate("window.__look()", &assert_look(&1, @dark))
  end

  test "a light or dark choice ignores the operating system's color scheme", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> choose_theme("light")
    |> emulate_color_scheme("dark")
    |> assert_has("html[data-theme=#{@light}]")
    |> assert_pressed("light")
    |> choose_theme("dark")
    |> emulate_color_scheme("light")
    |> assert_has("html[data-theme=#{@dark}]")
    |> assert_pressed("dark")
  end

  test "a choice made in one tab applies to the app's other open tabs", %{conn: conn} do
    other_tab = open_tab(conn)

    conn = conn |> visit(~p"/") |> assert_has("[data-phx-main].phx-connected")

    other_tab
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> choose_theme("light")
    |> assert_has("html[data-theme=#{@light}]")

    conn
    |> assert_has("html[data-theme=#{@light}]")
    |> assert_pressed("light")
  end

  test "clearing the site's storage in one tab returns the other open tabs to the default",
       %{conn: conn} do
    other_tab = open_tab(conn)

    conn =
      conn
      |> visit(~p"/")
      |> assert_has("[data-phx-main].phx-connected")
      |> choose_theme("light")
      |> assert_has("html[data-theme=#{@light}]")

    other_tab
    |> visit(~p"/")
    |> assert_has("html[data-theme=#{@light}]")
    |> Playwright.evaluate("localStorage.clear()")

    conn
    |> assert_has("html[data-theme=#{@dark}]")
    |> assert_pressed("dark")
  end

  test "the pressed button survives losing and regaining the connection", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> choose_theme("light")
    |> assert_pressed("light")
    |> Playwright.evaluate("window.liveSocket.disconnect()")
    |> assert_has("[data-phx-main].phx-client-error")
    |> Playwright.evaluate("window.liveSocket.connect()")
    |> assert_has("[data-phx-main].phx-connected")
    |> assert_pressed("light")
  end

  # The page's expected error is also written to the test log; show it only on failure.
  @tag :capture_log
  # One error only: LiveView's, reading storage as app.js starts.
  @tag browser_errors: ["SecurityError: Access is denied for this document."]
  test "with site storage blocked the page still renders its theme from the first frame",
       %{conn: conn} do
    # What Chromium does when site data is blocked: reading either storage throws. It
    # blocks the session cookie too, so LiveView cannot run there; the theme must not
    # depend on it.
    conn
    |> add_init_script("""
    for (const name of ["localStorage", "sessionStorage"]) {
      Object.defineProperty(window, name, {
        get() {
          throw new DOMException("Access is denied for this document.", "SecurityError");
        }
      });
    }
    """)
    |> visit(~p"/")
    |> assert_first_frame(@dark)
    |> assert_has("html[data-theme-choice=dark]")
  end

  test "with localStorage full the toggle still switches the theme", %{conn: conn} do
    # Reads work; every write to localStorage throws (sessionStorage, which LiveView
    # writes, still works).
    conn
    |> add_init_script("""
    const setItem = Storage.prototype.setItem;
    Storage.prototype.setItem = function (key, value) {
      if (this === window.localStorage) {
        throw new DOMException("The quota has been exceeded.", "QuotaExceededError");
      }
      return setItem.call(this, key, value);
    };
    """)
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> choose_theme("light")
    |> assert_has("html[data-theme=#{@light}]")
    |> assert_pressed("light")
  end

  test "the toggle's buttons are named for screen readers", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> Playwright.evaluate(
      ~s|[...document.querySelectorAll("#theme-toggle button")].map((b) => b.getAttribute("aria-label"))|,
      fn labels -> assert labels == ["System theme", "Light theme", "Dark theme"] end
    )
  end

  test "the toggle is a group named Theme for screen readers", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("#theme-toggle[role=group][aria-label=Theme]")
  end

  defp assert_pressed(conn, choice) do
    conn
    |> assert_has("#theme-toggle button[data-phx-theme=#{choice}][aria-pressed=true]")
    |> Playwright.evaluate(
      ~s|document.querySelectorAll('#theme-toggle button[aria-pressed="true"]').length|,
      fn pressed -> assert pressed == 1 end
    )
  end

  defp assert_first_frame(conn, theme) do
    conn
    |> Playwright.evaluate("window.__themeLog", fn log -> assert log == [theme] end)
    |> Playwright.evaluate("window.__firstFrame", &assert_look(&1, theme))
  end

  defp assert_look(look, theme) do
    background = @background[theme]
    assert look == %{"theme" => theme, "background" => background, "titleBar" => background}
  end
end
