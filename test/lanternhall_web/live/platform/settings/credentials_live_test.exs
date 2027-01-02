defmodule LanternhallWeb.Platform.Settings.CredentialsLiveTest do
  use LanternhallWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import Lanternhall.QueryBudget
  import Phoenix.LiveViewTest

  alias Lanternhall.Fixtures.CredentialStore
  alias Lanternhall.Platform.Credentials
  alias Lanternhall.Platform.Credentials.Credential
  alias Lanternhall.Platform.PlatformFeature
  alias Lanternhall.Platform.Vault
  alias Lanternhall.Repo

  @secret "s3cr3t-value"

  @feed "#credential-fixture_feed"
  @token "#credential-fixture_token"

  defp open(conn) do
    {:ok, view, _html} = live(conn, ~p"/settings/credentials")
    view
  end

  defp save(view, row, secret) do
    view |> form("#{row}-form", %{secret: secret}) |> render_submit()
    render(view)
  end

  defp click_delete(view, row) do
    view |> element("#{row}-delete") |> render_click()
    render(view)
  end

  defp status(view, row) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#{row} [role=status]")
    |> LazyHTML.text()
    |> String.split()
    |> Enum.join(" ")
  end

  defp rows(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("main section")
    |> LazyHTML.attribute("id")
  end

  defp holds_secret?(term), do: :erlang.term_to_binary(term) =~ @secret

  defp save_at(name, time) do
    :ok = Credentials.put(name, @secret)
    Repo.update_all(Credential, set: [updated_at: time])
  end

  defp log_of_crash(conn, send_event) do
    Process.flag(:trap_exit, true)
    view = open(conn)
    ref = Process.monitor(view.pid)

    capture_log(fn ->
      catch_exit(send_event.(view))
      assert_receive {:DOWN, ^ref, :process, _pid, _reason}
    end)
  end

  defp break(name) do
    :ok = Credentials.put(name, @secret)
    Repo.update_all(Credential, set: [value: Vault.encrypt(@secret, "another name")])
  end

  describe "the page" do
    test "is titled Credentials, in the document and in the top bar", %{conn: conn} do
      view = open(conn)

      assert page_title(view) == "Credentials · Lanternhall"
      assert has_element?(view, "header h1", "Credentials")
    end

    test "lists what the enabled features need, in their order", %{conn: conn} do
      in_order = ["credential-fixture_feed", "credential-fixture_token"]
      view = open(conn)
      assert rows(view) == in_order

      save(view, @feed, @secret)

      assert rows(view) == in_order
      assert conn |> open() |> rows() == in_order
    end

    test "shows each credential with its label, name, feature and help", %{conn: conn} do
      view = open(conn)

      assert has_element?(
               view,
               "#{@feed}[aria-labelledby=credential-fixture_feed-label] h2#{@feed}-label",
               "Fixture feed"
             )

      assert has_element?(view, @feed, "fixture_feed · fixture_core")

      assert has_element?(
               view,
               "#{@feed}-help",
               "The address of the feed, from its account page."
             )
    end

    test "says that no module needs a credential when none does", %{conn: conn} = context do
      put_install(context, features: [PlatformFeature])
      view = open(conn)

      assert has_element?(view, "#credentials-empty", "No enabled module needs a credential.")
      refute has_element?(view, "main section")
    end

    test "has no empty state while a module needs a credential", %{conn: conn} do
      refute conn |> open() |> has_element?("#credentials-empty")
    end
  end

  describe "the status" do
    test "is Missing for a credential with no value", %{conn: conn} do
      assert conn |> open() |> status(@feed) == "Missing"
    end

    test "is Set with the time of the save, in the zone of the install", %{conn: conn} do
      save_at("fixture_feed", ~U[2026-07-01 12:00:00.000000Z])
      view = open(conn)

      assert status(view, @feed) == "Set Saved 2026-07-01 08:00:00"
      assert has_element?(view, ~s|#{@feed} time[datetime="2026-07-01T12:00:00.000000Z"]|)
    end

    test "is Needs re-entry for a value that does not decrypt, until a new one is saved",
         %{conn: conn} do
      break("fixture_feed")
      view = open(conn)

      assert status(view, @feed) =~ ~r/^Needs re-entry Saved /
      assert has_element?(view, @feed, "does not decrypt with the vault key of this install")

      save(view, @feed, @secret)

      assert status(view, @feed) =~ ~r/^Set Saved /
      refute has_element?(view, @feed, "does not decrypt")
    end

    test "follows a change that was made elsewhere", %{conn: conn} do
      view = open(conn)

      :ok = Credentials.put("fixture_token", @secret)
      assert status(view, @token) =~ ~r/^Set Saved /
      assert status(view, @feed) == "Missing"

      :ok = Credentials.delete("fixture_token")
      assert status(view, @token) == "Missing"
    end
  end

  describe "a save" do
    test "stores the value and tells the form to empty itself", %{conn: conn} do
      view = open(conn)

      save(view, @feed, @secret)

      assert CredentialStore.value("fixture_feed") == {:ok, @secret}
      assert status(view, @feed) =~ ~r/^Set Saved /
      assert status(view, @token) == "Missing"
      assert_push_event(view, "credential-saved", told)
      assert told == %{name: "fixture_feed"}
    end

    test "leaves no value in the page, in its source or in the state of the page's process",
         %{conn: conn} do
      view = open(conn)
      :ok = Credentials.subscribe()

      refute save(view, @feed, @secret) =~ @secret
      refute conn |> get(~p"/settings/credentials") |> html_response(200) =~ @secret
      refute holds_secret?(Process.info(self(), :messages))
      refute holds_secret?(:sys.get_state(view.pid))
      refute holds_secret?(Process.info(view.pid, :dictionary))

      assert_received {Credentials, :set, "fixture_feed"}
      assert_push_event(view, "credential-saved", _payload, 0)
    end

    test "of white space alone stores nothing and says so", %{conn: conn} do
      view = open(conn)

      save(view, @feed, "  ")

      assert has_element?(view, "#flash-error", "Not saved: the value is empty.")
      assert status(view, @feed) == "Missing"
      assert Repo.all(Credential) == []
    end

    @tag :capture_log
    test "that the database refuses says so, keeps the stored value and does not empty the form",
         %{conn: conn} do
      :ok = Credentials.put("fixture_feed", "old")
      view = open(conn)
      CredentialStore.refuse("INSERT")

      save(view, @feed, @secret)

      assert has_element?(view, "#flash-error", "Not saved: the database refused it. Try again.")
      assert CredentialStore.value("fixture_feed") == {:ok, "old"}
      refute_push_event(view, "credential-saved", %{})
    end

    @tag :capture_log
    test "that the database refuses leaves no value in the page or in the state of its process",
         %{conn: conn} do
      view = open(conn)
      CredentialStore.refuse("INSERT")

      refute save(view, @feed, @secret) =~ @secret
      refute holds_secret?(:sys.get_state(view.pid))
      refute holds_secret?(Process.info(view.pid, :dictionary))
      assert has_element?(view, "#flash-error")
    end

    test "that is refused again takes the message away and says it again", %{conn: conn} do
      view = open(conn)
      save(view, @feed, "  ")
      assert has_element?(view, "#flash-error")

      answer = view |> form("#{@feed}-form", %{secret: "  "}) |> render_submit()
      refute answer =~ "Not saved"
      assert has_element?(view, "#flash-error", "Not saved: the value is empty.")
    end

    test "takes away the message of a refused one before it", %{conn: conn} do
      view = open(conn)
      save(view, @feed, "  ")

      save(view, @feed, @secret)

      refute has_element?(view, "#flash-error")
    end

    test "for a name that no enabled feature declares stores nothing and says so",
         %{conn: conn} do
      view = open(conn)

      render_hook(view, "save", %{"name" => "fixture_integration_key", "secret" => @secret})

      assert has_element?(
               view,
               "#flash-error",
               "Not saved: no enabled module needs this credential."
             )

      refute render(view) =~ @secret
      assert Repo.all(Credential) == []
    end
  end

  describe "a delete" do
    test "is offered only for a stored value", %{conn: conn} do
      break("fixture_token")
      view = open(conn)

      refute has_element?(view, "#{@feed}-delete")
      assert has_element?(view, "#{@token}-delete")
    end

    test "asks first, naming the credential", %{conn: conn} do
      :ok = Credentials.put("fixture_feed", @secret)

      assert conn
             |> open()
             |> has_element?(
               ~s|#{@feed}-delete[data-confirm^="Delete the value of Fixture feed?"]|
             )
    end

    test "removes the value of its own row", %{conn: conn} do
      :ok = Credentials.put("fixture_feed", @secret)
      :ok = Credentials.put("fixture_token", @secret)
      view = open(conn)

      click_delete(view, @feed)

      assert status(view, @feed) == "Missing"
      refute has_element?(view, "#{@feed}-delete")
      assert status(view, @token) =~ ~r/^Set Saved /
      assert Credentials.fetch("fixture_feed") == {:error, :missing}
      assert CredentialStore.value("fixture_token") == {:ok, @secret}
    end

    @tag :capture_log
    test "that the database refuses says so and keeps the value", %{conn: conn} do
      :ok = Credentials.put("fixture_feed", @secret)
      view = open(conn)
      CredentialStore.refuse("DELETE")

      click_delete(view, @feed)

      assert has_element?(
               view,
               "#flash-error",
               "Not deleted: the database refused it. Try again."
             )

      assert status(view, @feed) =~ ~r/^Set Saved /
      assert CredentialStore.value("fixture_feed") == {:ok, @secret}
    end

    @tag :capture_log
    test "that is refused again takes the message away and says it again", %{conn: conn} do
      :ok = Credentials.put("fixture_feed", @secret)
      view = open(conn)
      CredentialStore.refuse("DELETE")
      click_delete(view, @feed)
      assert has_element?(view, "#flash-error")

      answer = view |> element("#{@feed}-delete") |> render_click()
      refute answer =~ "Not deleted"
      assert has_element?(view, "#flash-error", "Not deleted: the database refused it.")
    end

    test "takes away the message of a refused save before it", %{conn: conn} do
      :ok = Credentials.put("fixture_feed", @secret)
      view = open(conn)
      save(view, @feed, "  ")

      click_delete(view, @feed)

      refute has_element?(view, "#flash-error")
    end

    test "for a name that no enabled feature declares removes nothing", %{conn: conn} do
      name = "fixture_integration_key"

      Repo.insert!(%Credential{
        name: name,
        feature: "fixture_integration",
        value: Vault.encrypt(@secret, name)
      })

      view = open(conn)

      render_hook(view, "delete", %{"name" => name})

      assert has_element?(
               view,
               "#flash-error",
               "Not deleted: no enabled module needs this credential."
             )

      assert [%Credential{name: ^name}] = Repo.all(Credential)
    end
  end

  describe "the field" do
    test "never holds a value, and hides what is typed", %{conn: conn} do
      :ok = Credentials.put("fixture_feed", @secret)
      view = open(conn)

      assert has_element?(view, "#{@feed}-secret[type=password][name=secret][required]")
      refute has_element?(view, "#{@feed}-secret[value]")
    end

    test "is marked so that Chrome and Edge do not offer to save it", %{conn: conn} do
      assert conn |> open() |> has_element?("#{@feed}-secret[autocomplete=one-time-code]")
    end

    test "is named by the label of its credential and described by its help", %{conn: conn} do
      view = open(conn)

      assert has_element?(view, "#{@feed} label[for=credential-fixture_feed-secret]")
      assert has_element?(view, "#{@feed}-secret[aria-describedby=credential-fixture_feed-help]")
    end

    test "is also described by the reason why it needs re-entry", %{conn: conn} do
      break("fixture_feed")

      assert conn |> open() |> has_element?("#{@feed}-help", "does not decrypt")
    end

    test "takes no text, no save and no delete before the page is connected", %{conn: conn} do
      :ok = Credentials.put("fixture_feed", @secret)

      before =
        conn |> get(~p"/settings/credentials") |> html_response(200) |> LazyHTML.from_document()

      for control <- ["#{@feed}-secret", "#{@feed}-form button[type=submit]", "#{@feed}-delete"] do
        assert before |> LazyHTML.query(control) |> LazyHTML.attribute("disabled") == [""]
        refute conn |> open() |> has_element?("#{control}[disabled]")
      end
    end

    test "is in a form that posts, so that no browser puts it into a URL", %{conn: conn} do
      assert conn
             |> open()
             |> has_element?(~s|form#{@feed}-form[method=post][action="/settings/credentials"]|)
    end

    test "is taken by no route when a browser posts it", %{conn: conn} do
      params = %{"name" => "fixture_feed", "secret" => @secret}

      assert conn |> post(~p"/settings/credentials", params) |> response(404)
    end
  end

  describe "the buttons" do
    test "name their credential to a screen reader", %{conn: conn} do
      :ok = Credentials.put("fixture_feed", @secret)
      view = open(conn)

      assert has_element?(view, ~s|#{@feed} button[aria-label="Save Fixture feed"]|, "Save")
      assert has_element?(view, ~s|#{@feed} button[aria-label="Delete Fixture feed"]|, "Delete")
    end
  end

  describe "the log" do
    @describetag :capture_log

    setup context do
      put_log_level(context, :debug)
    end

    test "of a save shows the event without the value", %{conn: conn} do
      view = open(conn)

      log = capture_log(fn -> save(view, @feed, @secret) end)

      assert log =~ ~s(HANDLE EVENT "save")
      assert log =~ ~s(Parameters: %{"name" => "fixture_feed", "secret" => "[FILTERED]"}\n)
      refute log =~ @secret
    end

    test "of a save that the database refuses shows the reason without the value", %{conn: conn} do
      view = open(conn)
      CredentialStore.refuse("INSERT")

      log = capture_log(fn -> save(view, @feed, @secret) end)

      assert log =~ ~s(the database refused credential "fixture_feed": refused by the test)
      refute log =~ @secret
    end

    test "of a save without a name shows the crash without the value", %{conn: conn} do
      log = log_of_crash(conn, &render_hook(&1, "save", %{"secret" => @secret}))

      assert log =~ "** (FunctionClauseError)"
      refute log =~ @secret
    end

    test "of a save whose value is no text shows the crash without the value", %{conn: conn} do
      send_form = &(&1 |> form("#{@feed}-form") |> render_submit(%{secret: %{a: @secret}}))
      log = log_of_crash(conn, send_form)

      assert log =~ "** (FunctionClauseError)"
      refute log =~ @secret
    end

    test "of an event that the page does not know shows the crash without the value",
         %{conn: conn} do
      params = %{"name" => "fixture_feed", "secret" => @secret}
      log = log_of_crash(conn, &render_hook(&1, "store", params))

      assert log =~ "** (FunctionClauseError)"
      refute log =~ @secret
    end
  end

  describe "the query budget" do
    test "is 1 query for the page as a document and 1 for its live mount", %{conn: conn} do
      conn = assert_max_queries(1, fn -> get(conn, ~p"/settings/credentials") end)

      {:ok, _view, _html} = assert_max_queries(1, fn -> live(conn) end)
    end

    test "is 2 queries for a save and 2 for a delete", %{conn: conn} do
      view = open(conn)

      assert_max_queries(2, fn -> save(view, @feed, @secret) end)
      assert_max_queries(2, fn -> click_delete(view, @feed) end)
    end
  end
end
