defmodule LanternhallWeb.E2E.Platform.CredentialsTest do
  use LanternhallWeb.E2ECase

  alias Lanternhall.Platform.Credentials
  alias Lanternhall.Repo
  alias PhoenixTest.Playwright

  @secret "s3cr3t-value"

  @feed "#credential-fixture_feed"
  @token "#credential-fixture_token"

  @places_that_hold_the_secret """
  (async () => {
    const source = await (await fetch(location.href)).text();
    const places = {
      page: document.documentElement.outerHTML,
      source,
      fields: [...document.querySelectorAll("input")].map((field) => field.value).join(),
      url: location.href,
      history: JSON.stringify(history.state),
      storage: JSON.stringify([{ ...localStorage }, { ...sessionStorage }]),
    };
    return Object.keys(places).filter((place) => places[place].includes("#{@secret}"));
  })()
  """

  defp open(conn) do
    conn
    |> visit(~p"/settings/credentials")
    |> assert_has("[data-phx-main].phx-connected")
  end

  defp assert_status(conn, row, status),
    do: assert_has(conn, "#{row} [role=status] [data-status]", text: status)

  defp save(conn, row, secret) do
    conn
    |> Playwright.type("#{row}-secret", secret)
    |> Playwright.press("#{row}-secret", "Enter")
  end

  defp assert_value(conn, row, value) do
    Playwright.evaluate(
      conn,
      ~s|document.querySelector("#{row}-secret").value|,
      &assert(&1 == value)
    )
  end

  defp assert_focus(conn, selector), do: assert_has(conn, "#{selector}:focus")

  describe "the Credentials page" do
    test "takes a value from Missing to Set and back to Missing, and never shows it",
         %{conn: conn} do
      conn
      |> visit(~p"/")
      |> assert_has("[data-phx-main].phx-connected")
      |> open_palette()
      |> type_into_focus("cred")
      |> Playwright.press("body", "Enter")
      |> assert_path(~p"/settings/credentials")
      |> assert_status(@feed, "Missing")
      |> refute_has("#{@feed}-delete")
      |> save(@feed, @secret)
      |> assert_status(@feed, "Set")
      |> assert_status(@token, "Missing")
      |> assert_value(@feed, "")
      |> Playwright.evaluate(@places_that_hold_the_secret, &assert(&1 == []))

      assert Credentials.fetch("fixture_feed") == {:ok, @secret}

      conn
      |> Playwright.click("#{@feed}-delete")
      |> assert_status(@feed, "Missing")
      |> refute_has("#{@feed}-delete")

      assert Credentials.fetch("fixture_feed") == {:error, :missing}
    end

    test "keeps the focus in the row after a save by Enter, a save by the button and a delete",
         %{conn: conn} do
      conn
      |> open()
      |> save(@feed, @secret)
      |> assert_status(@feed, "Set")
      |> assert_focus("#{@feed}-secret")
      |> Playwright.type("#{@feed}-secret", "another value")
      |> Playwright.press("#{@feed} button[type=submit]", "Space")
      |> assert_has("#{@feed}-secret:invalid")
      |> assert_focus("#{@feed} button[type=submit]")
      |> Playwright.press("#{@feed}-delete", "Enter")
      |> assert_status(@feed, "Missing")
      |> assert_focus("#{@feed}-secret")
    end

    @tag accept_dialogs: false
    test "deletes nothing when the question is answered with no", %{conn: conn} do
      :ok = Credentials.put("fixture_feed", @secret)

      conn
      |> open()
      |> with_dialog(
        fn %{message: message} ->
          assert message == "Delete the value of Fixture feed? This cannot be undone."
          :dismiss
        end,
        &Playwright.press(&1, "#{@feed}-delete", "Enter")
      )
      |> assert_focus("#{@feed}-delete")
      |> assert_status(@feed, "Set")

      assert Credentials.fetch("fixture_feed") == {:ok, @secret}
    end

    test "keeps what is typed in another row through a save", %{conn: conn} do
      conn
      |> open()
      |> Playwright.type("#{@token}-secret", "not saved yet")
      |> save(@feed, @secret)
      |> assert_status(@feed, "Set")
      |> assert_value(@token, "not saved yet")
    end

    @tag :capture_log
    test "takes the value again after a save that the database refused", %{conn: conn} do
      Repo.query!("""
      CREATE TRIGGER refuse_credentials BEFORE INSERT ON credentials
      BEGIN SELECT RAISE(ABORT, 'refused by the test'); END
      """)

      conn =
        conn
        |> open()
        |> save(@feed, @secret)
        |> assert_has("[data-phx-main].phx-error")
        |> assert_has("[data-phx-main].phx-connected")
        |> assert_status(@feed, "Missing")

      Repo.query!("DROP TRIGGER refuse_credentials")

      conn
      |> save(@feed, @secret)
      |> assert_status(@feed, "Set")
    end
  end

  describe "a form that is sent before the page's script runs" do
    @describetag :capture_log
    @describetag browser_context_opts: [java_script_enabled: false]
    @describetag browser_errors: [
                   "Failed to load resource: the server responded with a status of 404 (Not Found)"
                 ]

    test "stores nothing and leaves the value out of the URL", %{conn: conn} do
      conn
      |> visit(~p"/settings/credentials")
      |> save(@feed, @secret)
      |> assert_has("h1", text: "Not Found", exact: true)
      |> assert_path(~p"/settings/credentials", query_params: %{})

      assert Credentials.fetch("fixture_feed") == {:error, :missing}
    end
  end
end
