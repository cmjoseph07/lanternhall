defmodule LanternhallWeb.Platform.ShellTest do
  use LanternhallWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Lanternhall.Platform.{Features, PlatformFeature}

  defp entry(position, path, key),
    do: ~s|#nav > ul > li:nth-child(#{position}) > a[href="#{path}"][aria-keyshortcuts="#{key}"]|

  describe "the nav" do
    test "lists the enabled pages by position, each with its number key, and Settings on 0",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, entry(1, "/", 1), "Landing")
      assert has_element?(view, entry(2, "/fixtures/core", 2), "Fixture core")
      assert has_element?(view, entry(3, "/settings", 0), "Settings")
      refute has_element?(view, "#nav > ul > li:nth-child(4)")
    end

    test "shows each key beside its page", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, ~s|#nav a[href="/"] kbd|, "1")
      assert has_element?(view, ~s|#nav a[href="/fixtures/core"] kbd|, "2")
      assert has_element?(view, ~s|#nav > ul > li > a[href="/settings"] kbd|, "0")
    end

    test "has no entry for a feature the install leaves disabled", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      refute has_element?(view, ~s|#nav a[href="/fixtures/personal"]|)
    end

    test "marks a nav page as current, and not as the page, on a page below it", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/fixtures/core/fields")

      assert has_element?(view, ~s|#nav a[href="/fixtures/core"][aria-current=true]|)
      refute has_element?(view, ~s|#nav a[href="/"][aria-current]|)
    end

    test "marks the page the URL names as the current one", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/fixtures/core")

      assert has_element?(view, ~s|#nav a[href="/fixtures/core"][aria-current=page]|)
      refute has_element?(view, ~s|#nav a[href="/"][aria-current]|)
      refute has_element?(view, ~s|#nav a[href="/settings"][aria-current]|)
    end

    test "an entry navigates inside the live session, and the new page is the current one",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      {:ok, settings, _html} =
        view
        |> element(~s|#nav > ul > li > a[href="/settings"]|)
        |> render_click()
        |> follow_redirect(conn, ~p"/settings")

      assert has_element?(settings, ~s|#nav > ul > li > a[href="/settings"][aria-current=page]|)
      refute has_element?(settings, ~s|#nav a[href="/"][aria-current]|)
    end
  end

  describe "the nav of an install with every feature enabled" do
    setup context do
      put_install(context, features: Features.all())
    end

    test "keeps the keys dense in position order", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, entry(1, "/", 1), "Landing")
      assert has_element?(view, entry(2, "/fixtures/personal", 2), "Fixture personal")
      assert has_element?(view, entry(3, "/fixtures/core", 3), "Fixture core")
      assert has_element?(view, entry(4, "/settings", 0), "Settings")
      refute has_element?(view, "#nav > ul > li:nth-child(5)")
    end
  end

  describe "the nav of an install with the platform alone" do
    setup context do
      put_install(context, features: [PlatformFeature])
    end

    test "is Landing on 1 and Settings on 0", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, entry(1, "/", 1), "Landing")
      assert has_element?(view, entry(2, "/settings", 0), "Settings")
      refute has_element?(view, "#nav > ul > li:nth-child(3)")
    end
  end

  describe "the Settings sub-nav" do
    test "lists Install as the current page under Settings", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/settings")

      assert has_element?(
               view,
               ~s|#nav a[href="/settings"] + ul#settings-nav a[href="/settings"][aria-current=page]|,
               "Install"
             )
    end

    test "lists Install, Credentials and Call log, in this order", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/settings")

      assert has_element?(
               view,
               ~s|#settings-nav > li:nth-child(1) > a[href="/settings"]|,
               "Install"
             )

      assert has_element?(
               view,
               ~s|#settings-nav > li:nth-child(2) > a[href="/settings/credentials"]|,
               "Credentials"
             )

      assert has_element?(
               view,
               ~s|#settings-nav > li:nth-child(3) > a[href="/settings/call-log"]|,
               "Call log"
             )

      refute has_element?(view, "#settings-nav > li:nth-child(4)")
    end

    test "is shown, with Settings and Install marked, on a URL with a trailing slash",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/settings/")

      assert has_element?(view, ~s|#nav > ul > li > a[href="/settings"][aria-current=page]|)
      assert has_element?(view, ~s|#settings-nav a[href="/settings"][aria-current=page]|)
    end

    test "is not shown on a page outside Settings", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      refute has_element?(view, "#settings-nav")
    end
  end

  describe "the top bar" do
    test "holds the page title as the page's only h1", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/settings")

      assert has_element?(view, "header h1", "Settings")
      refute has_element?(view, "main h1")
    end

    test "links the logo mark to Landing", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/settings")

      assert has_element?(view, ~s|header a[href="/"][aria-label=Lanternhall] svg|)
    end

    test "holds the palette hint and the theme toggle", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "header #palette-hint kbd", "K")
      assert has_element?(view, "header #theme-toggle")
    end
  end
end
