defmodule LanternhallWeb.E2ECase do
  @moduledoc """
  Real-browser test case: `PhoenixTest.Playwright.Case` in headless Chromium
  against the test server, tagged `:e2e`.

  Every page of a test's browser context is watched from its first request, and the
  test fails when it ends if a console error or an uncaught page error happened in
  any of them. Chromium reports a Content-Security-Policy violation as a console error.

  `@tag browser_errors: [...]` lists the errors a test expects, in order, such as the
  browser's own report of a 404 page; the errors must match it exactly.
  `@tag browser_errors: ~r/.../` is for an error whose text or count varies: at least
  one error happened and every error matches.
  """
  use ExUnit.CaseTemplate

  alias LanternhallWeb.BrowserWatcher
  alias PhoenixTest.Playwright
  alias PlaywrightEx.BrowserContext

  using do
    quote do
      # Not async: the SQLite sandbox cannot share a database across concurrent tests.
      use PhoenixTest.Playwright.Case, async: false
      use LanternhallWeb, :verified_routes

      import LanternhallWeb.E2ECase

      @moduletag :e2e

      setup :watch_browser
    end
  end

  @doc """
  Watches the test's browser context and, when the test ends, asserts its errors
  are the ones under the `:browser_errors` tag.
  """
  def watch_browser(%{conn: conn} = context) do
    {:ok, watcher} = BrowserWatcher.start(conn)

    on_exit(fn ->
      try do
        assert_browser_errors(watcher, Map.get(context, :browser_errors, []))
      after
        BrowserWatcher.stop(watcher)
      end
    end)

    [browser_watcher: watcher]
  end

  @doc """
  Asserts the console errors and uncaught page errors of every page so far.
  """
  def assert_browser_errors(watcher, %Regex{} = pattern) do
    errors = BrowserWatcher.errors(watcher)

    assert errors != []
    assert Enum.reject(errors, &(&1 =~ pattern)) == []
  end

  def assert_browser_errors(watcher, expected) do
    assert BrowserWatcher.errors(watcher) == expected
  end

  @doc """
  Opens another page in the browser context of `conn` and returns a session on it.
  """
  def open_tab(conn) do
    {:ok, page} = BrowserContext.new_page(conn.context_id, timeout: timeout())

    %{conn | page_id: page.guid, frame_id: page.main_frame.guid}
  end

  @doc """
  Presses the "system", "light" or "dark" button of the top bar's theme toggle.
  """
  def choose_theme(conn, choice),
    do: Playwright.click(conn, "#theme-toggle button[data-phx-theme=#{choice}]")

  def open_palette(conn) do
    conn
    |> Playwright.press("body", "ControlOrMeta+k")
    |> PhoenixTest.assert_has("#palette-input:focus")
  end

  def type_into_focus(conn, text), do: Playwright.type(conn, "body", text)

  def install_clock(conn) do
    {:ok, _} = BrowserContext.clock_install(conn.context_id, timeout: timeout())

    conn
  end

  def pause_clock(conn) do
    send_message(conn.context_id, :clock_pause_at, %{
      time_number: System.os_time(:millisecond) + 1_000
    })

    conn
  end

  def advance_clock(conn, milliseconds) do
    {:ok, _} =
      BrowserContext.clock_fast_forward(conn.context_id, ticks: milliseconds, timeout: timeout())

    conn
  end

  @doc """
  Runs `script` in every page the browser context loads from now on, before the page's own
  scripts.
  """
  def add_init_script(conn, script) do
    {:ok, _} = BrowserContext.add_init_script(conn.context_id, source: script, timeout: timeout())

    conn
  end

  @doc """
  Switches the emulated operating system color scheme and returns once the page's media
  query `change` event has fired. The page's own listener was added first, so it has run by
  then too.
  """
  def emulate_color_scheme(conn, scheme) do
    conn =
      Playwright.evaluate(conn, """
      void (window.__schemeChanged = new Promise((resolve) =>
        matchMedia("(prefers-color-scheme: dark)").addEventListener("change", resolve, { once: true })))
      """)

    send_message(conn.page_id, :emulate_media, %{color_scheme: scheme})
    Playwright.evaluate(conn, "window.__schemeChanged.then(() => true)", &assert(&1))
  end

  @doc """
  Sends a Chrome DevTools Protocol method to the page and returns the result, its keys all
  strings.
  """
  def cdp_send(conn, method) do
    %{result: %{session: %{guid: session}}} =
      send_message(conn.context_id, "newCDPSession", %{page: %{guid: conn.page_id}})

    %{result: %{result: result}} = send_message(session, :send, %{method: method})
    string_keys(result)
  end

  # PlaywrightEx has no function yet for `page.emulateMedia` or a CDP session
  # (https://playwright.dev/docs/api/class-page, https://playwright.dev/docs/api/class-cdpsession).
  defp send_message(guid, method, params) do
    reply = PlaywrightEx.send(%{guid: guid, method: method, params: params}, timeout: timeout())

    refute Map.has_key?(reply, :error), "#{method} failed: #{inspect(reply)}"
    reply
  end

  # PlaywrightEx turns a result key into an atom only where that atom happens to exist.
  defp string_keys(map) when is_map(map),
    do: Map.new(map, fn {key, value} -> {to_string(key), string_keys(value)} end)

  defp string_keys(list) when is_list(list), do: Enum.map(list, &string_keys/1)
  defp string_keys(value), do: value

  defp timeout, do: Playwright.Config.global(:timeout)
end
