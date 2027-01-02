defmodule LanternhallWeb.E2E.Platform.CredentialsTest do
  use LanternhallWeb.E2ECase

  alias Lanternhall.Fixtures.CredentialStore
  alias Lanternhall.Platform.Credentials
  alias Phoenix.LiveView.Debug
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
      cookies: document.cookie,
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

  defp process_of_page(conn) do
    test = self()

    Playwright.evaluate(
      conn,
      ~s|document.querySelector("[data-phx-main]").id|,
      &send(test, {:page, &1})
    )

    assert_receive {:page, id}
    [page] = for %{topic: "lv:" <> ^id, pid: pid} <- Debug.list_liveviews(), do: pid
    page
  end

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

      assert CredentialStore.value("fixture_feed") == {:ok, @secret}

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

    test "stays as wide as the window with a label of 300 characters and no space", %{conn: conn} do
      conn
      |> open()
      |> Playwright.evaluate(
        """
        (() => {
          document.querySelector("#{@feed}-label label").textContent = "x".repeat(300);
          return document.documentElement.scrollWidth <= innerWidth;
        })()
        """,
        &assert(&1)
      )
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

      assert CredentialStore.value("fixture_feed") == {:ok, @secret}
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
    test "keeps the typed value and the focus after a save that the database refused",
         %{conn: conn} do
      :ok = Credentials.put("fixture_feed", "old")
      CredentialStore.refuse("INSERT")

      conn =
        conn
        |> open()
        |> save(@feed, @secret)
        |> assert_has("#flash-error", text: "Not saved: the database refused it. Try again.")
        |> assert_value(@feed, @secret)
        |> assert_focus("#{@feed}-secret")

      CredentialStore.allow()

      conn
      |> Playwright.press("#{@feed}-secret", "Enter")
      |> refute_has("#flash-error")
      |> assert_value(@feed, "")

      assert CredentialStore.value("fixture_feed") == {:ok, @secret}
    end
  end

  describe "a save while the app is out of reach" do
    test "keeps the typed value until it is saved", %{conn: conn} do
      :ok = Credentials.put("fixture_feed", "old")

      conn =
        conn
        |> open()
        |> Playwright.type("#{@feed}-secret", @secret)
        |> Playwright.evaluate("new Promise((resolve) => liveSocket.disconnect(() => resolve()))")
        |> Playwright.click("#{@feed} button[type=submit]")
        |> Playwright.evaluate("liveSocket.connect()")
        |> assert_has("[data-phx-main].phx-connected")
        |> assert_value(@feed, @secret)

      assert CredentialStore.value("fixture_feed") == {:ok, "old"}

      conn
      |> Playwright.click("#{@feed} button[type=submit]")
      |> assert_has("#{@feed}-secret:invalid")
      |> assert_value(@feed, "")

      assert CredentialStore.value("fixture_feed") == {:ok, @secret}
    end
  end

  describe "a save whose page stops before it answers" do
    @describetag :capture_log

    test "keeps the typed value until it is saved", %{conn: conn} do
      conn = conn |> open() |> Playwright.type("#{@feed}-secret", @secret)
      page = process_of_page(conn)
      :sys.suspend(page)

      conn =
        conn
        |> Playwright.press("#{@feed}-secret", "Enter")
        |> assert_has("#{@feed}-form.phx-submit-loading")

      Process.exit(page, :kill)

      conn =
        conn
        |> assert_has("#{@feed}-form:not(.phx-submit-loading)")
        |> assert_has("[data-phx-main].phx-connected")
        |> assert_value(@feed, @secret)

      assert Credentials.fetch("fixture_feed") == {:error, :missing}

      conn
      |> Playwright.press("#{@feed}-secret", "Enter")
      |> assert_status(@feed, "Set")
      |> assert_value(@feed, "")
    end
  end

  describe "in a browser that runs no script" do
    @describetag browser_context_opts: [java_script_enabled: false]

    test "a credential can be neither typed nor saved", %{conn: conn} do
      conn
      |> visit(~p"/settings/credentials")
      |> assert_has("#{@feed}-secret:disabled")
      |> assert_has("#{@feed} button[type=submit]:disabled")
    end
  end
end
