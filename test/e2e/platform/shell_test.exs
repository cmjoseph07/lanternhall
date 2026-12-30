defmodule LanternhallWeb.E2E.Platform.ShellTest do
  use LanternhallWeb.E2ECase

  alias PhoenixTest.Playwright

  @nav_icons """
  Array.from(document.querySelectorAll("#nav a > [class*='hero-']"), (icon) => {
    const { maskImage, backgroundColor } = getComputedStyle(icon);
    const { width, height } = icon.getBoundingClientRect();
    return {
      page: icon.closest("a").getAttribute("href"),
      drawn: maskImage.startsWith("url(") && backgroundColor !== "rgba(0, 0, 0, 0)",
      width,
      height
    };
  })
  """

  test "every nav entry draws its icon", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> Playwright.evaluate(@nav_icons, fn icons ->
      assert icons ==
               for(
                 page <- ["/", "/fixtures/core", "/settings"],
                 do: %{"page" => page, "drawn" => true, "width" => 20, "height" => 20}
               )
    end)
  end

  describe "the palette hint" do
    for {platform, shown, hidden} <- [
          {"MacIntel", "⌘", "Ctrl"},
          {"iPhone", "⌘", "Ctrl"},
          {"iPad", "⌘", "Ctrl"},
          {"Win32", "Ctrl", "⌘"},
          {"Linux x86_64", "Ctrl", "⌘"}
        ] do
      test "reads #{shown} K where the browser reports the platform #{platform}", %{conn: conn} do
        conn
        |> add_init_script("""
        Object.defineProperty(Navigator.prototype, "platform", { get: () => "#{unquote(platform)}" });
        """)
        |> visit(~p"/")
        |> assert_has("#palette-hint kbd", text: unquote(shown), exact: true)
        |> assert_has("#palette-hint kbd", text: "K", exact: true)
        |> refute_has("#palette-hint kbd", text: unquote(hidden), exact: true)
        |> assert_has("#palette-hint kbd", count: 2)
      end
    end
  end
end
