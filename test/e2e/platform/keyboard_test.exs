defmodule LanternhallWeb.E2E.Platform.KeyboardTest do
  use LanternhallWeb.E2ECase

  alias Lanternhall.Fixtures.Features.SearchWatch
  alias PhoenixTest.Playwright
  alias PlaywrightEx.Frame

  @record_keys """
  window.__keys = { firstDocument: false, followed: 0, last: null };
  window.addEventListener("phx:page-loading-start", (event) => {
    if (event.detail.kind === "redirect") window.__keys.followed += 1;
  });
  window.addEventListener("keydown", (event) => { window.__keys.last = event; }, true);
  """

  @last_key """
  (({ firstDocument, followed, last }) => ({
    first_document: firstDocument,
    followed,
    key: last.key,
    held: ["shiftKey", "ctrlKey", "altKey", "metaKey"].filter((modifier) => last[modifier]),
    taken: last.defaultPrevented
  }))(window.__keys)
  """

  @record_sent_events """
  window.__sent = [];
  WebSocket.prototype.send = new Proxy(WebSocket.prototype.send, {
    apply(send, socket, [frame]) {
      window.__sent.push(frame);
      return Reflect.apply(send, socket, [frame]);
    }
  });
  """

  setup %{conn: conn} do
    add_init_script(conn, @record_keys)
    :ok
  end

  defp assert_sent(conn, event, times) do
    Playwright.evaluate(
      conn,
      ~s|window.__sent.filter((frame) => frame.includes('"event":"#{event}"')).length|,
      &assert(&1 == times)
    )
  end

  defp open(conn, path) do
    conn
    |> visit(path)
    |> assert_has("[data-phx-main].phx-connected")
    |> Playwright.evaluate("window.__keys.firstDocument = true")
  end

  defp press(conn, key), do: Playwright.press(conn, "body", key)

  defp blur(conn), do: Playwright.evaluate(conn, "document.activeElement.blur()")

  defp assert_last_key(conn, expected) do
    Playwright.evaluate(conn, @last_key, &assert(&1 == expected))
  end

  defp followed(key, times) do
    %{
      "first_document" => true,
      "followed" => times,
      "key" => key,
      "held" => [],
      "taken" => true
    }
  end

  defp left_alone(key, held \\ []) do
    %{
      "first_document" => true,
      "followed" => 0,
      "key" => key,
      "held" => held,
      "taken" => false
    }
  end

  defp taken(key, held \\ []), do: %{left_alone(key, held) | "taken" => true}

  defp report_platform(conn, platform) do
    add_init_script(conn, """
    Object.defineProperty(Navigator.prototype, "platform", { get: () => "#{platform}" });
    """)
  end

  defp click_at(conn, selector, x, y) do
    {:ok, _} =
      Frame.click(conn.frame_id,
        selector: selector,
        position: %{x: x, y: y},
        timeout: Playwright.Config.global(:timeout)
      )

    conn
  end

  defp open_fixture_layer(conn) do
    conn
    |> open(~p"/fixtures/core/fields")
    |> Playwright.click("#fixture-layer-toggle")
    |> assert_has("#fixture-layer")
  end

  defp dispatch_keydown(conn, key) do
    Playwright.evaluate(conn, """
    void document.activeElement.dispatchEvent(
      new KeyboardEvent("keydown", { ...#{JSON.encode!(key)}, bubbles: true, cancelable: true })
    )
    """)
  end

  defp field_value(conn, id, expected) do
    Playwright.evaluate(
      conn,
      ~s|document.getElementById("#{id}").value|,
      &assert(&1 == expected)
    )
  end

  @palette_boxes """
  (() => {
    const box = (element) => {
      const { top, bottom } = element.getBoundingClientRect();
      return { top, bottom };
    };
    const list = document.getElementById("palette-results");
    return {
      window: window.innerHeight,
      panel: box(document.getElementById("palette-panel")),
      list: box(list),
      overflows: list.scrollHeight > list.clientHeight,
      active: box(list.querySelector("[aria-selected=true]"))
    };
  })()
  """

  describe "a number key" do
    test "follows its nav entry in one document: 0 to Settings, 2 to the second page, 1 to Landing",
         %{conn: conn} do
      conn
      |> open(~p"/")
      |> press("0")
      |> assert_path(~p"/settings")
      |> assert_has("#install")
      |> assert_has(~s|#nav a[href="/settings"][aria-current=page]|)
      |> press("2")
      |> assert_path(~p"/fixtures/core")
      |> assert_has("#fixture-core")
      |> press("1")
      |> assert_path(~p"/")
      |> assert_has("#app-version")
      |> assert_last_key(followed("1", 3))
    end

    test "works while a link or a button has the focus", %{conn: conn} do
      conn
      |> open(~p"/fixtures/core/fields")
      |> Playwright.evaluate(~s|document.getElementById("fixture-layer-toggle").focus()|)
      |> press("1")
      |> assert_path(~p"/")
      |> assert_has("#app-version")
      |> Playwright.evaluate(
        "window.__keys.last.target.id",
        &assert(&1 == "fixture-layer-toggle")
      )
    end

    test "held down is not followed again by its repeats", %{conn: conn} do
      conn
      |> open(~p"/settings")
      |> Playwright.evaluate("""
      void document.body.dispatchEvent(
        new KeyboardEvent("keydown", { key: "1", repeat: true, bubbles: true, cancelable: true })
      )
      """)
      |> assert_last_key(left_alone("1"))
    end

    test "with no page on it is left alone", %{conn: conn} do
      conn
      |> open(~p"/")
      |> press("9")
      |> assert_last_key(left_alone("9"))
    end

    for field <- ~w(input textarea editable) do
      test "typed into the #{field} goes to the field, and follows the nav once focus has left",
           %{conn: conn} do
        typed =
          ~s|(({ value, textContent }) => (value ?? textContent).trim())(document.getElementById("fixture-#{unquote(field)}"))|

        conn
        |> open(~p"/fixtures/core/fields")
        |> Playwright.press("#fixture-#{unquote(field)}", "1")
        |> assert_last_key(left_alone("1"))
        |> Playwright.evaluate(typed, &assert(&1 == "1"))
        |> blur()
        |> press("1")
        |> assert_path(~p"/")
        |> assert_has("#app-version")
      end
    end

    test "pressed in the select is left alone, and follows the nav once focus has left",
         %{conn: conn} do
      conn
      |> open(~p"/fixtures/core/fields")
      |> Playwright.press("#fixture-select", "1")
      |> assert_last_key(left_alone("1"))
      |> blur()
      |> press("1")
      |> assert_path(~p"/")
      |> assert_has("#app-version")
    end

    for {keys, key, held} <- [
          {"Shift+Numpad0", "0", "shiftKey"},
          {"Control+0", "0", "ctrlKey"},
          {"Alt+0", "0", "altKey"},
          {"Meta+0", "0", "metaKey"}
        ] do
      test "pressed as #{keys} is left alone", %{conn: conn} do
        conn
        |> open(~p"/")
        |> press(unquote(keys))
        |> assert_last_key(left_alone(unquote(key), [unquote(held)]))
        |> assert_path(~p"/")
      end
    end

    test "is left alone while a layer is open, and follows the nav once it is closed",
         %{conn: conn} do
      conn
      |> open(~p"/fixtures/core/fields")
      |> Playwright.click("#fixture-layer-toggle")
      |> assert_has("#fixture-layer")
      |> press("1")
      |> assert_last_key(left_alone("1"))
      |> Playwright.click("#fixture-layer-toggle")
      |> refute_has("#fixture-layer")
      |> press("1")
      |> assert_path(~p"/")
      |> assert_has("#app-version")
    end
  end

  describe "the palette shortcut" do
    for {platform, chord, held, other, other_held} <- [
          {"MacIntel", "Meta+k", "metaKey", "Control+k", "ctrlKey"},
          {"Linux x86_64", "Control+k", "ctrlKey", "Meta+k", "metaKey"}
        ] do
      test "is #{chord} where the browser reports the platform #{platform}, and #{other} is left alone",
           %{conn: conn} do
        conn
        |> report_platform(unquote(platform))
        |> open(~p"/")
        |> press(unquote(other))
        |> assert_last_key(left_alone("k", [unquote(other_held)]))
        |> press(unquote(chord))
        |> assert_has("#palette-input:focus")
        |> assert_last_key(taken("k", [unquote(held)]))
      end
    end

    for {platform, chord, held} <- [
          {"MacIntel", "Meta+k", "Meta+Shift+k"},
          {"MacIntel", "Meta+k", "Meta+Alt+k"},
          {"MacIntel", "Meta+k", "Meta+Control+k"},
          {"Linux x86_64", "Control+k", "Control+Shift+k"},
          {"Linux x86_64", "Control+k", "Control+Alt+k"},
          {"Linux x86_64", "Control+k", "Control+Meta+k"}
        ] do
      test "pressed as #{held} is left alone where the browser reports the platform #{platform}",
           %{conn: conn} do
        conn
        |> report_platform(unquote(platform))
        |> open(~p"/")
        |> press(unquote(held))
        |> Playwright.evaluate("window.__keys.last.defaultPrevented", &refute/1)
        |> press(unquote(chord))
        |> assert_has("#palette-input:focus")
      end
    end

    test "pressed again closes the palette and returns the focus to where it was",
         %{conn: conn} do
      conn
      |> open(~p"/fixtures/core/fields")
      |> Playwright.evaluate(~s|document.getElementById("fixture-layer-toggle").focus()|)
      |> open_palette()
      |> press("ControlOrMeta+k")
      |> refute_has("#palette-dialog")
      |> assert_has("#fixture-layer-toggle:focus")
    end

    test "works from inside a field, and what is typed next goes to the palette",
         %{conn: conn} do
      conn
      |> open(~p"/fixtures/core/fields")
      |> Playwright.press("#fixture-input", "ControlOrMeta+k")
      |> assert_has("#palette-input:focus")
      |> type_into_focus("x")
      |> field_value("palette-input", "x")
      |> field_value("fixture-input", "")
    end

    test "works while Caps Lock makes the key a capital K", %{conn: conn} do
      conn
      |> report_platform("MacIntel")
      |> open(~p"/")
      |> dispatch_keydown(%{key: "K", metaKey: true})
      |> assert_has("#palette-input:focus")
    end

    test "held down toggles once", %{conn: conn} do
      conn
      |> report_platform("MacIntel")
      |> open(~p"/")
      |> press("Meta+k")
      |> assert_has("#palette-input:focus")
      |> dispatch_keydown(%{key: "k", metaKey: true, repeat: true})
      |> assert_last_key(taken("k", ["metaKey"]))
      |> press("ArrowDown")
      |> assert_has("#palette-option-1[aria-selected=true]")
      |> press("Meta+k")
      |> refute_has("#palette-dialog")
    end
  end

  describe "the open palette" do
    test "moves the active entry by ArrowDown and ArrowUp, and the caret stays where it is",
         %{conn: conn} do
      conn
      |> open(~p"/")
      |> open_palette()
      |> type_into_focus("s")
      |> assert_has("#palette-option-0[aria-selected=true]", text: "Settings")
      |> press("ArrowDown")
      |> assert_has("#palette-option-1[aria-selected=true]", text: "Theme: system")
      |> assert_last_key(taken("ArrowDown"))
      |> press("ArrowDown")
      |> assert_has("#palette-option-2[aria-selected=true]", text: "Fixture fields")
      |> press("ArrowUp")
      |> assert_has("#palette-option-1[aria-selected=true]")
      |> assert_last_key(taken("ArrowUp"))
      |> Playwright.evaluate(
        ~s|document.getElementById("palette-input").selectionStart|,
        &assert(&1 == 1)
      )
    end

    for {keys, held} <- [
          {"Shift+ArrowDown", "shiftKey"},
          {"Control+ArrowDown", "ctrlKey"},
          {"Alt+ArrowDown", "altKey"},
          {"Meta+ArrowDown", "metaKey"}
        ] do
      test "leaves an arrow pressed as #{keys} to the field", %{conn: conn} do
        conn
        |> open(~p"/")
        |> open_palette()
        |> press(unquote(keys))
        |> assert_last_key(left_alone("ArrowDown", [unquote(held)]))
        |> press("ArrowDown")
        |> assert_has("#palette-option-1[aria-selected=true]")
      end
    end

    test "leaves an arrow pressed during a text composition to the field", %{conn: conn} do
      conn
      |> open(~p"/")
      |> open_palette()
      |> dispatch_keydown(%{key: "ArrowDown", isComposing: true})
      |> assert_last_key(left_alone("ArrowDown"))
      |> press("ArrowDown")
      |> assert_has("#palette-option-1[aria-selected=true]")
      |> press("ArrowDown")
      |> assert_has("#palette-option-2[aria-selected=true]")
    end

    @tag browser_context_opts: [viewport: %{width: 1024, height: 320}]
    test "in a short window stays inside it and scrolls the active entry into view",
         %{conn: conn} do
      conn = conn |> open(~p"/") |> open_palette()

      conn = Enum.reduce(1..6, conn, fn _, conn -> press(conn, "ArrowDown") end)

      conn
      |> assert_has("#palette-option-6[aria-selected=true]")
      |> Playwright.evaluate(@palette_boxes, fn boxes ->
        assert boxes["overflows"]
        assert boxes["panel"]["top"] >= 0
        assert boxes["panel"]["bottom"] <= boxes["window"]
        assert boxes["active"]["bottom"] <= boxes["list"]["bottom"]
      end)

      conn = Enum.reduce(1..6, conn, fn _, conn -> press(conn, "ArrowUp") end)

      conn
      |> assert_has("#palette-option-0[aria-selected=true]")
      |> Playwright.evaluate(@palette_boxes, fn boxes ->
        assert boxes["active"]["top"] >= boxes["list"]["top"]
      end)
    end

    test "takes a typed digit into its field", %{conn: conn} do
      conn
      |> open(~p"/")
      |> open_palette()
      |> type_into_focus("1")
      |> field_value("palette-input", "1")
      |> assert_last_key(left_alone("1"))
      |> assert_path(~p"/")
    end

    test "runs the entry that is clicked, and the number keys work on the page it opens",
         %{conn: conn} do
      conn
      |> open(~p"/")
      |> open_palette()
      |> Playwright.click("#palette-option-2")
      |> assert_path(~p"/settings")
      |> assert_has("#install")
      |> refute_has("#palette-dialog")
      |> press("1")
      |> assert_path(~p"/")
      |> assert_has("#app-version")
    end

    test "closes on a click outside its panel and returns the focus to where it was",
         %{conn: conn} do
      conn
      |> open(~p"/fixtures/core/fields")
      |> Playwright.evaluate(~s|document.getElementById("fixture-layer-toggle").focus()|)
      |> open_palette()
      |> click_at("#palette-dialog", 8, 8)
      |> refute_has("#palette-dialog")
      |> assert_has("#fixture-layer-toggle:focus")
    end

    test "stays open, its field focused, on a click inside its panel", %{conn: conn} do
      conn
      |> open(~p"/")
      |> open_palette()
      |> click_at("#palette-form", 4, 4)
      |> press("ArrowDown")
      |> assert_has("#palette-option-1[aria-selected=true]")
      |> assert_has("#palette-input:focus")
    end

    test "places the caret where its field is clicked", %{conn: conn} do
      conn
      |> open(~p"/")
      |> open_palette()
      |> type_into_focus("settings")
      |> field_value("palette-input", "settings")
      |> click_at("#palette-input", 40, 16)
      |> Playwright.evaluate(
        ~s|document.getElementById("palette-input").selectionStart|,
        &assert(&1 < 8)
      )
    end

    test "keeps the focus in its field on Tab and on Shift+Tab", %{conn: conn} do
      conn
      |> open(~p"/")
      |> open_palette()
      |> press("Tab")
      |> assert_has("#palette-input:focus")
      |> press("Shift+Tab")
      |> assert_has("#palette-input:focus")
    end

    test "leaves a flash above its backdrop", %{conn: conn} do
      conn
      |> open(~p"/fixtures/core?flashes")
      |> assert_has("#flash-info")
      |> open_palette()
      |> Playwright.evaluate(
        """
        (() => {
          const flash = document.getElementById("flash-info");
          const { left, top, right, bottom } = flash.getBoundingClientRect();
          return flash.contains(document.elementFromPoint((left + right) / 2, (top + bottom) / 2));
        })()
        """,
        &assert/1
      )
    end

    test "closes when a live navigation changes the page under it", %{conn: conn} do
      conn
      |> open(~p"/")
      |> open_palette()
      |> Playwright.evaluate(~s|void window.liveSocket.js().navigate("/settings")|)
      |> assert_path(~p"/settings")
      |> assert_has("#install")
      |> refute_has("#palette-dialog")
      |> open_palette()
    end

    test "is one element for the whole visit, whatever page is open", %{conn: conn} do
      conn
      |> open(~p"/")
      |> Playwright.evaluate(~s|void (window.__palette = document.getElementById("palette"))|)
      |> press("0")
      |> assert_path(~p"/settings")
      |> assert_has("#install")
      |> Playwright.evaluate(
        ~s|window.__palette.isConnected && window.__palette === document.getElementById("palette")|,
        &assert/1
      )
      |> open_palette()
    end
  end

  describe "typing in the open palette" do
    test "lists what a feature finds among the static entries, and Enter runs it",
         %{conn: conn} do
      conn
      |> open(~p"/")
      |> open_palette()
      |> type_into_focus("la")
      |> assert_has("#palette-option-0[aria-selected=true]", text: "Lab")
      |> assert_has("#palette-option-0", text: "Fixture finds")
      |> assert_has("#palette-option-1", text: "Landing")
      |> assert_has("#palette-option-4", text: "Flagpole")
      |> press("Enter")
      |> assert_path(~p"/fixtures/core/fields")
      |> assert_has("#fixture-input")
      |> refute_has("#palette-dialog")
    end

    test "lists no dynamic entry of the last visit after an entry opened a page",
         %{conn: conn} do
      conn
      |> install_clock()
      |> open(~p"/")
      |> open_palette()
      |> pause_clock()
      |> type_into_focus("la")
      |> advance_clock(50)
      |> assert_has("#palette-option-0[aria-selected=true]", text: "Lab")
      |> press("Enter")
      |> assert_path(~p"/fixtures/core/fields")
      |> assert_has("#fixture-input")
      |> open_palette()
      |> type_into_focus("la")
      |> refute_has("#palette-option-1")
      |> assert_has("#palette-option-0", text: "Landing")
    end

    test "filters the static entries at each key, and asks the features once, 50 ms after the last key",
         %{conn: conn} do
      SearchWatch.start()

      conn
      |> install_clock()
      |> open(~p"/")
      |> open_palette()
      |> pause_clock()
      |> type_into_focus("la")
      |> refute_has("#palette-option-1")
      |> assert_has("#palette-option-0", text: "Landing")
      |> advance_clock(49)
      |> type_into_focus("b")
      |> assert_has("#palette-empty", text: "No matches")
      |> advance_clock(49)

      refute_receive {:asked, _feature, _query}, 100

      conn
      |> advance_clock(1)
      |> assert_has("#palette-option-0", text: "Lab")
      |> assert_has("#palette-option-1", text: "Oak lab")

      assert_received {:asked, :fixture_core, "lab"}

      conn
      |> press("ArrowDown")
      |> assert_has("#palette-option-1[aria-selected=true]")
      |> advance_clock(50)

      refute_receive {:asked, _feature, _query}, 100
    end

    test "sends the features' search 50 ms after a key, and not for a key before the palette closed",
         %{conn: conn} do
      conn
      |> add_init_script(@record_sent_events)
      |> install_clock()
      |> open(~p"/")
      |> open_palette()
      |> pause_clock()
      |> type_into_focus("l")
      |> refute_has("#palette-option-3")
      |> advance_clock(49)
      |> assert_sent("search_dynamic", 0)
      |> advance_clock(1)
      |> assert_sent("search_dynamic", 1)
      |> type_into_focus("a")
      |> press("Escape")
      |> refute_has("#palette-dialog")
      |> advance_clock(50)
      |> assert_sent("search_dynamic", 1)
    end
  end

  describe "Escape" do
    test "with no layer open is left alone", %{conn: conn} do
      conn
      |> open(~p"/")
      |> press("Escape")
      |> assert_last_key(left_alone("Escape"))
    end

    test "closes the palette and returns the focus to the field it was in", %{conn: conn} do
      conn
      |> open(~p"/fixtures/core/fields")
      |> Playwright.press("#fixture-input", "ControlOrMeta+k")
      |> assert_has("#palette-input:focus")
      |> press("Escape")
      |> refute_has("#palette-dialog")
      |> assert_last_key(taken("Escape"))
      |> assert_has("#fixture-input:focus")
    end

    test "closes only the top layer: the palette first, then the layer under it",
         %{conn: conn} do
      conn
      |> open_fixture_layer()
      |> open_palette()
      |> press("Escape")
      |> assert_has("#fixture-layer")
      |> refute_has("#palette-dialog")
      |> press("Escape")
      |> refute_has("#fixture-layer")
      |> assert_last_key(taken("Escape"))
      |> press("Escape")
      |> assert_last_key(left_alone("Escape"))
    end

    for {keys, held} <- [
          {"Shift+Escape", "shiftKey"},
          {"Control+Escape", "ctrlKey"},
          {"Alt+Escape", "altKey"},
          {"Meta+Escape", "metaKey"}
        ] do
      test "pressed as #{keys} is left alone", %{conn: conn} do
        conn
        |> open_fixture_layer()
        |> press(unquote(keys))
        |> assert_last_key(left_alone("Escape", [unquote(held)]))
        |> assert_has("#fixture-layer")
      end
    end

    test "pressed during a text composition is left alone", %{conn: conn} do
      conn
      |> open(~p"/")
      |> open_palette()
      |> dispatch_keydown(%{key: "Escape", isComposing: true})
      |> assert_last_key(left_alone("Escape"))
      |> press("ArrowDown")
      |> assert_has("#palette-option-1[aria-selected=true]")
    end

    test "held down closes no layer by its repeats", %{conn: conn} do
      conn
      |> open_fixture_layer()
      |> dispatch_keydown(%{key: "Escape", repeat: true})
      |> assert_last_key(left_alone("Escape"))
      |> assert_has("#fixture-layer")
    end
  end

  describe "the keyboard tour" do
    test "goes by number keys, the palette and browser back, all in one document",
         %{conn: conn} do
      conn
      |> open(~p"/")
      |> press("0")
      |> assert_path(~p"/settings")
      |> assert_has("#install")
      |> press("1")
      |> assert_path(~p"/")
      |> assert_has("#app-version")
      |> open_palette()
      |> type_into_focus("sett")
      |> press("Enter")
      |> assert_path(~p"/settings")
      |> assert_has("#install")
      |> refute_has("#palette-dialog")
      |> Playwright.evaluate("history.back()")
      |> assert_path(~p"/")
      |> assert_has("#app-version")
      |> Playwright.evaluate("window.__keys", fn keys ->
        assert keys["firstDocument"]
        assert keys["followed"] == 3
      end)
    end
  end

  describe "browser back" do
    test "returns to the page a number key left, in the same document", %{conn: conn} do
      conn
      |> open(~p"/")
      |> press("0")
      |> assert_path(~p"/settings")
      |> assert_has("#install")
      |> Playwright.evaluate("history.back()")
      |> assert_path(~p"/")
      |> assert_has("#app-version")
      |> assert_last_key(followed("0", 1))
    end

    test "closes the open palette, and the shortcut opens it again on the page it returned to",
         %{conn: conn} do
      conn
      |> add_init_script(@record_sent_events)
      |> open(~p"/")
      |> press("0")
      |> assert_path(~p"/settings")
      |> assert_has("#install")
      |> assert_sent("close", 0)
      |> open_palette()
      |> Playwright.evaluate("history.back()")
      |> assert_path(~p"/")
      |> assert_has("#app-version")
      |> refute_has("#palette-dialog")
      |> assert_sent("close", 1)
      |> open_palette()
      |> type_into_focus("2")
      |> field_value("palette-input", "2")
    end

    for {keys, key, held} <- [
          {"Alt+ArrowLeft", "ArrowLeft", "altKey"},
          {"Meta+BracketLeft", "[", "metaKey"}
        ] do
      test "by #{keys} is left to the browser", %{conn: conn} do
        conn
        |> open(~p"/settings")
        |> press(unquote(keys))
        |> assert_last_key(left_alone(unquote(key), [unquote(held)]))
      end
    end
  end
end
