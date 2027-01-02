defmodule LanternhallWeb.NavTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias LanternhallWeb.Nav

  @settings %{label: "Settings", path: "/settings", position: 1000, icon: "hero-cog-6-tooth"}

  defp page(number) do
    %{label: "Page #{number}", path: "/page-#{number}", position: number, icon: "hero-home"}
  end

  defp links(pages, current_path, selector) do
    (&Nav.nav/1)
    |> render_component(pages: pages, current_path: current_path)
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(selector)
  end

  defp entries(pages) do
    for link <- links(pages, "/page-1", "#nav > ul > li > a") do
      {LazyHTML.attribute(link, "href"), LazyHTML.attribute(link, "aria-keyshortcuts"),
       link |> LazyHTML.query("kbd") |> LazyHTML.text()}
    end
  end

  defp marks(pages, current_path) do
    for link <- links(pages, current_path, "#nav a[aria-current]") do
      {link |> LazyHTML.text() |> String.split() |> hd(),
       LazyHTML.attribute(link, "aria-current")}
    end
  end

  describe "the current page" do
    @landing %{label: "Landing", path: "/", position: 10, icon: "hero-home"}
    @page_1 %{label: "Page 1", path: "/page-1", position: 20, icon: "hero-home"}
    @pages [@landing, @page_1, @settings]

    test "is the page whose path the URL names" do
      assert marks(@pages, "/page-1") == [{"Page", ["page"]}]
      assert marks(@pages, "/") == [{"Landing", ["page"]}]
    end

    test "is marked on a path with a trailing slash too" do
      assert marks(@pages, "/page-1/") == [{"Page", ["page"]}]
    end

    test "is a page below a nav page, which is then marked as current, and not as the page" do
      assert marks(@pages, "/page-1/items/7") == [{"Page", ["true"]}]
    end

    test "is none of the nav pages on a path that only starts with the letters of one" do
      assert marks(@pages, "/page-10") == []
      assert marks(@pages, "/elsewhere") == []
    end
  end

  describe "the Settings sub-nav" do
    test "is shown on Settings, where Install is the current page" do
      assert marks([@settings], "/settings") == [{"Settings", ["page"]}, {"Install", ["page"]}]
    end

    test "is shown on Settings with a trailing slash" do
      assert marks([@settings], "/settings/") == [{"Settings", ["page"]}, {"Install", ["page"]}]
    end

    test "is shown on a sub-page, which is the current page, with Settings marked as current" do
      assert marks([@settings], "/settings/call-log") ==
               [{"Settings", ["true"]}, {"Call", ["page"]}]

      assert marks([@settings], "/settings/call-log/") ==
               [{"Settings", ["true"]}, {"Call", ["page"]}]
    end

    test "is not shown outside Settings" do
      assert marks([page(1), @settings], "/page-1") == [{"Page", ["page"]}]
      assert marks([page(1), @settings], "/settings-old") == []

      for path <- ["/page-1", "/settings-old"] do
        assert Enum.empty?(links([page(1), @settings], path, "#settings-nav"))
      end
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
