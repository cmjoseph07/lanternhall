defmodule LanternhallWeb.E2E.Platform.FontsTest do
  use LanternhallWeb.E2ECase

  alias PhoenixTest.Playwright

  test "system font stacks only: no font file, font face or preload", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> Playwright.evaluate(
      """
      (() => {
        const code = document.body.appendChild(document.createElement("code"));
        const result = {
          fontFaces: document.fonts.size,
          fontRequests: performance.getEntriesByType("resource")
            .filter((e) => e.initiatorType === "css" || /\\.(woff2?|ttf|otf|eot)(\\?|$)/.test(e.name))
            .map((e) => e.name),
          preloads: [...document.querySelectorAll("link[rel=preload]")].map((l) => l.href),
          sans: getComputedStyle(document.body).fontFamily,
          mono: getComputedStyle(code).fontFamily
        };
        code.remove();
        return result;
      })()
      """,
      fn result ->
        assert %{"fontFaces" => 0, "fontRequests" => [], "preloads" => []} = result
        assert result["sans"] =~ ~r/^system-ui, /
        assert result["mono"] =~ ~r/^ui-monospace, /
      end
    )
  end
end
