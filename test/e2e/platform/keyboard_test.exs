defmodule LanternhallWeb.E2E.Platform.KeyboardTest do
  use LanternhallWeb.E2ECase

  alias PhoenixTest.Playwright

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

  setup %{conn: conn} do
    add_init_script(conn, @record_keys)
    :ok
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
