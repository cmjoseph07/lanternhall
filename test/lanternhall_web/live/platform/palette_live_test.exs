defmodule LanternhallWeb.Platform.PaletteLiveTest do
  use LanternhallWeb.ConnCase, async: false

  import Lanternhall.QueryBudget
  import Phoenix.LiveViewTest

  alias Lanternhall.Fixtures.Features.SearchWatch
  alias Lanternhall.Platform.Features

  @labels [
    "Landing",
    "Fixture core",
    "Settings",
    "Credentials",
    "Call log",
    "Theme: dark",
    "Theme: light",
    "Theme: system",
    "Fixture fields"
  ]

  setup %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    %{view: view, palette: find_live_child(view, "palette")}
  end

  defp toggle(palette), do: render_hook(palette, "toggle")

  defp open_palette(%{palette: palette}) do
    toggle(palette)
    :ok
  end

  defp type(palette, query),
    do: palette |> form("#palette-form", %{query: query}) |> render_change()

  defp pause(palette), do: render_hook(palette, "search_dynamic")

  defp enter(palette), do: palette |> form("#palette-form") |> render_submit()

  defp open?(palette), do: has_element?(palette, "#palette-dialog")

  defp option(position, extra \\ ""), do: "#palette-results > #palette-option-#{position}#{extra}"

  defp assert_listed(palette, labels) do
    for {label, position} <- Enum.with_index(labels) do
      assert has_element?(palette, option(position, "[role=option]"), label)
    end

    refute has_element?(palette, option(length(labels)))
  end

  defp assert_active(palette, position) do
    assert has_element?(palette, option(position, "[aria-selected=true]"))

    assert has_element?(
             palette,
             "#palette-input[aria-activedescendant=palette-option-#{position}]"
           )

    refute has_element?(
             palette,
             "#palette-results > [aria-selected=true]:not(#palette-option-#{position})"
           )
  end

  defp closed_in?(html) do
    html |> LazyHTML.from_fragment() |> LazyHTML.query("#palette-dialog") |> Enum.empty?()
  end

  describe "the page" do
    for path <- ["/", "/settings", "/fixtures/core", "/fixtures/core/fields"] do
      test "#{path} holds the palette, closed", %{conn: conn} do
        {:ok, view, _html} = live(conn, unquote(path))

        refute view |> find_live_child("palette") |> open?()
      end
    end
  end

  describe "the toggle" do
    test "opens the dialog on every entry of the index, the first one active",
         %{palette: palette} do
      toggle(palette)

      assert open?(palette)
      assert_listed(palette, @labels)
      assert_active(palette, 0)
    end

    test "shows each entry's group beside its label", %{palette: palette} do
      toggle(palette)

      assert has_element?(palette, option(0), "Pages")
      assert has_element?(palette, option(3), "Settings")
      assert has_element?(palette, option(5), "Theme")
      assert has_element?(palette, option(8), "Fixtures")
    end

    test "closes the open dialog", %{palette: palette} do
      toggle(palette)
      toggle(palette)

      refute open?(palette)
    end

    test "opens on an empty query and the first entry, whatever the last visit left",
         %{palette: palette} do
      toggle(palette)
      type(palette, "the")
      render_hook(palette, "next")
      toggle(palette)
      toggle(palette)

      assert has_element?(palette, ~s|#palette-input[value=""]|)
      assert_listed(palette, @labels)
      assert_active(palette, 0)
    end
  end

  describe "the dialog" do
    setup :open_palette

    test "is a named modal dialog", %{palette: palette} do
      assert has_element?(
               palette,
               ~s|#palette-dialog[role=dialog][aria-modal=true][aria-label="Command palette"]|
             )
    end

    test "holds a named combobox that controls a named listbox", %{palette: palette} do
      assert has_element?(
               palette,
               "#palette-dialog input#palette-input[role=combobox][aria-label]" <>
                 "[aria-autocomplete=list][aria-controls=palette-results][aria-expanded=true]"
             )

      assert has_element?(palette, "#palette-dialog ul#palette-results[role=listbox][aria-label]")
    end

    test "says the list is collapsed and names no entry while nothing matches",
         %{palette: palette} do
      type(palette, "zzz")

      assert has_element?(
               palette,
               "#palette-input[aria-expanded=false]:not([aria-activedescendant])"
             )

      assert has_element?(palette, "#palette-results[hidden]")
      assert has_element?(palette, "#palette-empty[role=status]", "No matches")
    end

    test "keeps the status empty while something matches", %{palette: palette} do
      refute has_element?(palette, "#palette-results[hidden]")
      refute has_element?(palette, "#palette-empty", "No matches")
    end

    test "takes no query longer than 100 characters", %{palette: palette} do
      type(palette, String.duplicate("s", 150))

      assert has_element?(
               palette,
               ~s|#palette-input[maxlength="100"][value="#{String.duplicate("s", 100)}"]|
             )
    end
  end

  describe "typing" do
    setup :open_palette

    test "lists the matches, best first, and makes the first one active", %{palette: palette} do
      type(palette, "s")

      assert_listed(palette, ["Settings", "Theme: system", "Credentials", "Fixture fields"])
      assert_active(palette, 0)
    end

    test "makes the first match active again after the arrows moved", %{palette: palette} do
      render_hook(palette, "next")
      type(palette, "the")

      assert_listed(palette, ["Theme: dark", "Theme: light", "Theme: system"])
      assert_active(palette, 0)
    end

    test "finds Call log, a page that the nav lists under Settings, and Enter opens it",
         %{view: view, palette: palette} do
      type(palette, "call")

      assert_listed(palette, ["Call log"])

      enter(palette)
      assert_redirect(view, ~p"/settings/call-log")
    end

    test "finds an entry by a keyword", %{palette: palette} do
      type(palette, "inputs")

      assert_listed(palette, ["Fixture fields"])
    end

    test "keeps what was typed in the field", %{palette: palette} do
      type(palette, "sett")

      assert has_element?(palette, ~s|#palette-input[value="sett"]|)
    end

    test "runs no query", %{palette: palette} do
      assert_max_queries(0, fn -> type(palette, "sett") end)

      assert_listed(palette, ["Settings"])
    end
  end

  describe "a pause in the typing" do
    setup %{palette: palette} do
      SearchWatch.start()
      toggle(palette)
      :ok
    end

    test "adds what the features find, ranked with the static entries", %{palette: palette} do
      type(palette, "la")
      assert_listed(palette, ["Landing"])

      pause(palette)

      assert_listed(palette, ["Lab", "Landing", "Lantern", "Oak lab", "Flagpole"])
      assert has_element?(palette, option(0), "Fixture finds")
    end

    test "asks each feature once, for the query the server holds", %{palette: palette} do
      type(palette, "  LA ")
      refute_received {:asked, _feature, _query}

      render_hook(palette, "search_dynamic", %{"query" => "oak"})

      assert_received {:asked, :fixture_core, "la"}
      refute_received {:asked, _feature, _query}
      assert_listed(palette, ["Lab", "Landing", "Lantern", "Oak lab", "Flagpole"])
    end

    test "asks no feature while the field is empty", %{palette: palette} do
      pause(palette)

      refute_received {:asked, _feature, _query}
      assert_listed(palette, @labels)
    end

    test "keeps the first entry active when a dynamic entry comes first", %{palette: palette} do
      type(palette, "la")
      pause(palette)

      assert has_element?(palette, option(0), "Lab")
      assert_active(palette, 0)
    end

    test "keeps the entry the arrows moved to active, wherever it lands", %{palette: palette} do
      type(palette, "l")
      render_hook(palette, "next")
      render_hook(palette, "next")
      assert has_element?(palette, option(2, "[aria-selected=true]"), "Theme: light")

      pause(palette)

      assert_listed(palette, [
        "Lab",
        "Landing",
        "Lantern",
        "Oak lab",
        "Call log",
        "Theme: light",
        "Flagpole",
        "Credentials",
        "Fixture fields"
      ])

      assert_active(palette, 5)
    end

    test "makes the first entry active when the one the arrows moved to is gone",
         %{palette: palette} do
      type(palette, "la")
      pause(palette)
      type(palette, "lg")
      assert_listed(palette, ["Landing", "Call log", "Flagpole", "Theme: light"])
      render_hook(palette, "next")
      render_hook(palette, "next")
      assert has_element?(palette, option(2, "[aria-selected=true]"), "Flagpole")

      pause(palette)

      assert_listed(palette, ["Landing", "Call log", "Theme: light"])
      assert_active(palette, 0)
    end

    test "leaves a list with no match as it is", %{palette: palette} do
      type(palette, "zzz")
      pause(palette)

      assert has_element?(palette, "#palette-empty[role=status]", "No matches")
      assert has_element?(palette, "#palette-input:not([aria-activedescendant])")
    end

    test "runs the dynamic entry that Enter is pressed on", %{view: view, palette: palette} do
      type(palette, "lab")
      pause(palette)
      assert_listed(palette, ["Lab", "Oak lab"])

      assert palette |> enter() |> closed_in?()
      assert_redirect(view, ~p"/fixtures/core/fields")
    end
  end

  describe "typing after a pause" do
    setup %{palette: palette} do
      SearchWatch.start()
      toggle(palette)
      type(palette, "la")
      pause(palette)
      assert_received {:asked, :fixture_core, "la"}
      :ok
    end

    test "keeps the dynamic entries that still match, and asks no feature",
         %{palette: palette} do
      type(palette, "lab")

      assert_listed(palette, ["Lab", "Oak lab"])
      assert_active(palette, 0)
      refute_received {:asked, _feature, _query}
    end

    test "lists the static entries alone once the field is empty", %{palette: palette} do
      type(palette, "")

      assert_listed(palette, @labels)
    end

    test "lists no dynamic entry of the last visit after the palette closed",
         %{palette: palette} do
      toggle(palette)
      toggle(palette)
      type(palette, "la")

      assert_listed(palette, ["Landing"])
    end

    test "lists no dynamic entry of the last visit after the close event",
         %{palette: palette} do
      render_hook(palette, "close")
      toggle(palette)
      type(palette, "la")

      assert_listed(palette, ["Landing"])
    end

    test "lists no dynamic entry of the last visit after Enter ran an event entry",
         %{palette: palette} do
      type(palette, "light")
      enter(palette)
      assert_push_event(palette, "platform:theme-light", %{})
      toggle(palette)
      type(palette, "la")

      assert_listed(palette, ["Landing"])
    end
  end

  describe "the arrows" do
    setup :open_palette

    test "move the active entry down and up", %{palette: palette} do
      render_hook(palette, "next")
      render_hook(palette, "next")
      assert_active(palette, 2)

      render_hook(palette, "previous")
      assert_active(palette, 1)
    end

    test "stop at the first entry", %{palette: palette} do
      render_hook(palette, "previous")

      assert_active(palette, 0)
    end

    test "stop at the last entry", %{palette: palette} do
      for _ <- 1..10, do: render_hook(palette, "next")

      assert_active(palette, 8)
    end

    test "leave a list with no match as it is", %{palette: palette} do
      type(palette, "zzz")
      render_hook(palette, "next")
      render_hook(palette, "previous")

      assert has_element?(palette, "#palette-input:not([aria-activedescendant])")
    end

    test "run no query", %{palette: palette} do
      assert_max_queries(0, fn ->
        render_hook(palette, "next")
        render_hook(palette, "previous")
      end)
    end
  end

  describe "Enter" do
    setup :open_palette

    test "on a page entry closes the palette and opens the page",
         %{view: view, palette: palette} do
      type(palette, "sett")

      assert palette |> enter() |> closed_in?()
      assert_redirect(view, ~p"/settings")
    end

    test "runs the entry the arrows moved to", %{view: view, palette: palette} do
      render_hook(palette, "next")
      enter(palette)

      assert_redirect(view, ~p"/fixtures/core")
    end

    test "on an event entry closes the palette and tells the page", %{palette: palette} do
      type(palette, "light")
      enter(palette)

      assert_push_event(palette, "platform:theme-light", %{})
      refute open?(palette)
    end

    test "does nothing while nothing matches", %{view: view, palette: palette} do
      type(palette, "zzz")
      enter(palette)

      assert open?(palette)
      refute_redirected(view, ~p"/")
    end
  end

  describe "a click" do
    setup :open_palette

    test "on an entry runs that entry", %{view: view, palette: palette} do
      palette |> element(option(2)) |> render_click()

      assert_redirect(view, ~p"/settings")
    end

    for position <- [9, -1, "0", 1.5, nil] do
      test "on place #{inspect(position)}, which the list does not hold, runs nothing",
           %{palette: palette} do
        render_hook(palette, "run", %{"position" => unquote(position)})

        assert open?(palette)
        assert_active(palette, 0)
      end
    end
  end

  describe "the close event" do
    test "closes the open dialog", %{palette: palette} do
      toggle(palette)
      render_hook(palette, "close")

      refute open?(palette)
    end
  end

  describe "a closed palette" do
    for {event, params} <- [
          {"close", %{}},
          {"search", %{"query" => "sett"}},
          {"search_dynamic", %{}},
          {"next", %{}},
          {"previous", %{}},
          {"run", %{"query" => ""}},
          {"run", %{"position" => 0}}
        ] do
      test "takes #{event} with #{inspect(params)} and stays closed",
           %{view: view, palette: palette} do
        render_hook(palette, unquote(event), unquote(Macro.escape(params)))

        refute open?(palette)
        refute_redirected(view, ~p"/")
      end
    end
  end

  describe "a closed palette, sent a search and then a run," do
    test "runs nothing", %{view: view, palette: palette} do
      render_hook(palette, "search", %{"query" => "sett"})
      render_hook(palette, "run", %{"position" => 0})

      refute open?(palette)
      refute_redirected(view, ~p"/settings")
    end
  end

  describe "the palette of an install with every feature enabled" do
    setup context do
      put_install(context, features: Features.all())
    end

    test "lists and runs the entry of a feature the test install leaves disabled",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")
      palette = find_live_child(view, "palette")

      toggle(palette)
      type(palette, "greet")
      assert_listed(palette, ["Fixture greeting"])

      enter(palette)
      assert_push_event(palette, "fixture_personal:greet", %{})
    end

    test "asks a feature the test install leaves disabled, and lists and runs what it finds",
         %{conn: conn} do
      SearchWatch.start()
      {:ok, view, _html} = live(conn, ~p"/")
      palette = find_live_child(view, "palette")

      toggle(palette)
      type(palette, "lark")
      pause(palette)

      assert_received {:asked, :fixture_core, "lark"}
      assert_received {:asked, :fixture_personal, "lark"}
      assert_listed(palette, ["Lark"])

      enter(palette)
      assert_push_event(palette, "fixture_personal:lark", %{})
    end
  end

  describe "the palette of the test install" do
    test "lists no entry of a disabled feature", %{palette: palette} do
      toggle(palette)
      type(palette, "greet")

      assert_listed(palette, [])
    end

    test "never asks a disabled feature, and lists nothing it would find", %{palette: palette} do
      SearchWatch.start()

      toggle(palette)
      type(palette, "lark")
      pause(palette)

      assert_received {:asked, :fixture_core, "lark"}
      refute_received {:asked, _feature, _query}
      assert_listed(palette, [])
    end
  end
end
