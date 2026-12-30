defmodule LanternhallWeb.E2E.Platform.FeatureGateTest do
  use LanternhallWeb.E2ECase

  import LanternhallWeb.ConnCase, only: [put_install: 2]

  alias Lanternhall.Platform.Config
  alias Lanternhall.Platform.Features
  alias PhoenixTest.Playwright

  # The browser reports the 404 as a console error, which the Playwright driver logs.
  @tag :capture_log
  @tag browser_errors: [
         "Failed to load resource: the server responded with a status of 404 (Not Found)"
       ]
  test "following a live link into a disabled feature lands on the 404 page",
       %{conn: conn} do
    conn
    |> visit(~p"/fixtures/core")
    |> assert_has("[data-phx-main].phx-connected")
    |> click_link("#to-fixture-personal", "Disabled fixture page")
    |> assert_path(~p"/fixtures/personal")
    |> assert_has("h1", text: "Not Found", exact: true)
    |> refute_has("#fixture-personal")
  end

  describe "the next page loads" do
    @describetag :capture_log
    @describetag browser_errors: [
                   "Failed to load resource: the server responded with a status of 404 (Not Found)"
                 ]

    test "after a live navigation into a disabled feature", %{conn: conn} do
      conn |> live_navigate("/fixtures/personal") |> assert_not_found_then_home_loads()
    end

    test "after a live navigation to a URL with no route", %{conn: conn} do
      conn |> live_navigate("/no-such-page") |> assert_not_found_then_home_loads()
    end

    test "after a direct visit to a disabled feature", %{conn: conn} do
      conn |> visit(~p"/fixtures/personal") |> assert_not_found_then_home_loads()
    end

    test "after an open window of a feature reconnects once the feature is disabled",
         %{conn: conn} = context do
      enabled = Config.get().features
      put_install(context, features: Features.all())

      conn =
        conn
        |> visit(~p"/fixtures/personal")
        |> assert_has("[data-phx-main].phx-connected")
        |> assert_has("#fixture-personal")

      put_install(context, features: enabled)

      conn
      |> Playwright.evaluate("void liveSocket.disconnect(() => liveSocket.connect())")
      |> assert_not_found_then_home_loads()
    end
  end

  defp live_navigate(conn, path) do
    conn
    |> visit(~p"/fixtures/core")
    |> assert_has("[data-phx-main].phx-connected")
    |> Playwright.evaluate("void liveSocket.js().navigate('#{path}')")
  end

  defp assert_not_found_then_home_loads(conn) do
    conn
    |> assert_has("h1", text: "Not Found", exact: true)
    |> Playwright.evaluate("document.cookie", &refute(&1 =~ "__phoenix_reload_status__"))
    |> visit(~p"/")
    |> assert_has("#app-version")
  end
end
