defmodule LanternhallWeb.E2E.Platform.ErrorPageTest do
  use LanternhallWeb.E2ECase

  alias PhoenixTest.Playwright

  @moduletag :capture_log

  @not_found "Failed to load resource: the server responded with a status of 404 (Not Found)"
  @server_error "Failed to load resource: the server responded with a status of 500 (Internal Server Error)"

  @look """
  (() => {
    const bar = document.querySelector("body > header");
    const mark = bar.querySelector("a[aria-label=Lanternhall] svg").getBoundingClientRect();
    return {
      theme: document.documentElement.getAttribute("data-theme"),
      page: getComputedStyle(document.documentElement).backgroundColor,
      bar: getComputedStyle(bar).backgroundColor,
      bar_height: bar.getBoundingClientRect().height,
      mark: [mark.width, mark.height],
      text: getComputedStyle(document.querySelector("h1")).color,
      font: getComputedStyle(document.body).fontFamily.split(",")[0],
      scripts: document.scripts.length
    };
  })()
  """

  @dark %{
    "theme" => "lanternhall-dark",
    "page" => "rgb(18, 18, 34)",
    "bar" => "rgb(12, 12, 24)",
    "bar_height" => 48,
    "mark" => [28, 28],
    "text" => "rgb(233, 231, 245)",
    "font" => "system-ui",
    "scripts" => 1
  }

  @light %{
    @dark
    | "theme" => "lanternhall-light",
      "page" => "rgb(255, 255, 255)",
      "bar" => "rgb(244, 243, 249)",
      "text" => "rgb(18, 18, 34)"
  }

  defp assert_look(conn, expected), do: Playwright.evaluate(conn, @look, &assert(&1 == expected))

  defp store_theme(conn, choice),
    do: Playwright.evaluate(conn, ~s|localStorage.setItem("phx:theme", "#{choice}")|)

  @tag browser_errors: [@not_found, @not_found]
  test "a URL with no route shows the 404 page in the shell's look, dark and light",
       %{conn: conn} do
    conn
    |> visit("/no-such-page")
    |> assert_has("h1", text: "Not Found", exact: true)
    |> assert_has("#error-status", text: "404", exact: true)
    |> assert_has("title", text: "Not Found · Lanternhall")
    |> assert_look(@dark)
    |> store_theme("light")
    |> visit("/no-such-page")
    |> assert_has("#error-status", text: "404", exact: true)
    |> assert_look(@light)
  end

  @tag browser_errors: [@server_error, @server_error]
  test "a page that fails shows the 500 page in the shell's look, dark and light",
       %{conn: conn} do
    conn
    |> visit(~p"/fixtures/core?exit")
    |> assert_has("h1", text: "Internal Server Error", exact: true)
    |> assert_has("#error-status", text: "500", exact: true)
    |> assert_has("title", text: "Internal Server Error · Lanternhall")
    |> assert_look(@dark)
    |> store_theme("light")
    |> visit(~p"/fixtures/core?exit")
    |> assert_has("#error-status", text: "500", exact: true)
    |> assert_look(@light)
  end

  @tag browser_errors: [@not_found]
  test "the 404 page leads back to Landing by its link", %{conn: conn} do
    conn
    |> visit("/no-such-page")
    |> click_link("#error-home", "Back to Landing")
    |> assert_path(~p"/")
    |> assert_has("#app-version")
    |> assert_has("[data-phx-main].phx-connected")
  end

  @tag browser_errors: [@not_found]
  test "the 404 page leads back to Landing by the logo mark", %{conn: conn} do
    conn
    |> visit("/no-such-page")
    |> Playwright.click("header a[aria-label=Lanternhall]")
    |> assert_path(~p"/")
    |> assert_has("#app-version")
    |> assert_has("[data-phx-main].phx-connected")
  end
end
