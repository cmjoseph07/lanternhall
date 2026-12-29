defmodule LanternhallWeb.E2E.Platform.LogoTest do
  use LanternhallWeb.E2ECase

  alias PhoenixTest.Playwright

  test "the logo is inline and its wordmark follows the theme's text color", %{conn: conn} do
    wordmark_and_text =
      ~s|[getComputedStyle(document.querySelector('#landing-logo svg g[fill="currentColor"]')).fill, | <>
        ~s|getComputedStyle(document.documentElement).color]|

    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> Playwright.evaluate(wordmark_and_text, fn [fill, text] ->
      assert fill == text
      assert fill == "rgb(233, 231, 245)"
    end)
    |> choose_theme("light")
    |> assert_has("html[data-theme=lanternhall-light]")
    |> Playwright.evaluate(wordmark_and_text, fn [fill, text] ->
      assert fill == text
      assert fill == "rgb(18, 18, 34)"
    end)
  end
end
