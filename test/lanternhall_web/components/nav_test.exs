defmodule LanternhallWeb.NavTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias LanternhallWeb.Nav

  @settings %{label: "Settings", path: "/settings", position: 1000, icon: "hero-cog-6-tooth"}

  defp page(number) do
    %{label: "Page #{number}", path: "/page-#{number}", position: number, icon: "hero-home"}
  end

  defp entries(pages, current_path \\ "/page-1") do
    links =
      (&Nav.nav/1)
      |> render_component(pages: pages, current_path: current_path)
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#nav > ul > li > a")

    for link <- links do
      {LazyHTML.attribute(link, "href"), LazyHTML.attribute(link, "aria-keyshortcuts"),
       link |> LazyHTML.query("kbd") |> LazyHTML.text()}
    end
  end

  test "gives 1 to 9 to the first nine pages, and no key to a page past the ninth" do
    assert entries(Enum.map(1..11, &page/1)) ==
             for(n <- 1..9, do: {["/page-#{n}"], ["#{n}"], "#{n}"}) ++
               [{["/page-10"], [], ""}, {["/page-11"], [], ""}]
  end

  test "gives 0 to Settings, which takes none of the keys 1 to 9" do
    assert entries(Enum.map(1..9, &page/1) ++ [@settings]) ==
             for(n <- 1..9, do: {["/page-#{n}"], ["#{n}"], "#{n}"}) ++
               [{["/settings"], ["0"], "0"}]
  end

  test "keeps the order of the pages it is given" do
    assert [{["/settings"], ["0"], "0"}, {["/page-7"], ["1"], "1"}, {["/page-3"], ["2"], "2"}] =
             entries([@settings, page(7), page(3)])
  end
end
