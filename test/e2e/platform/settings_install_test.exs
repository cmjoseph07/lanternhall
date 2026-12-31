defmodule LanternhallWeb.E2E.Platform.SettingsInstallTest do
  use LanternhallWeb.E2ECase

  test "Settings > Install opens in Chromium, LiveView connects, no console error or CSP violation",
       %{conn: conn} do
    conn
    |> visit(~p"/settings")
    |> assert_has("[data-phx-main].phx-connected")
    |> assert_has("#install-kind", text: "personal")
    |> assert_has("#uptime")
  end

  @tag browser_context_opts: [viewport: %{width: 1920, height: 1080}]
  test "Settings > Install keeps its narrow column in a wide window", %{conn: conn} do
    conn
    |> visit(~p"/settings")
    |> assert_has("[data-phx-main].phx-connected")
    |> PhoenixTest.Playwright.evaluate(
      ~s|document.getElementById("install").getBoundingClientRect().width|,
      &assert(&1 == 768)
    )
  end
end
