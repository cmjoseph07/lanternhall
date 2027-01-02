defmodule Lanternhall.Platform.CredentialsTest do
  use Lanternhall.DataCase

  import ExUnit.CaptureLog
  import Lanternhall.QueryBudget
  import LanternhallWeb.ConnCase, only: [put_install: 2, put_log_level: 2]

  alias Lanternhall.Fixtures.CredentialStore
  alias Lanternhall.Fixtures.Features.{Core, Integration, Invalid}
  alias Lanternhall.Platform.{Credentials, PlatformFeature, Vault}
  alias Lanternhall.Platform.Credentials.Credential

  @secret "s3cr3t-value"

  defp stored(name), do: Repo.get_by!(Credential, name: name)

  defp change_vault_key do
    previous = Application.fetch_env!(:lanternhall, Vault)
    on_exit(fn -> Application.put_env(:lanternhall, Vault, previous) end)
    Application.put_env(:lanternhall, Vault, key: String.duplicate("another!", 4))
  end

  defp use_a_database_that_does_not_open do
    repo =
      start_supervised!(
        {Repo,
         name: nil,
         database: Path.join(__ENV__.file, "none.db"),
         pool: DBConnection.ConnectionPool,
         pool_size: 1,
         queue_target: 1,
         queue_interval: 1}
      )

    Repo.put_dynamic_repo(repo)
  end

  defp store_for_a_disabled_feature do
    [%{name: name}] = Integration.credentials()

    Repo.insert!(%Credential{
      name: name,
      feature: "fixture_integration",
      value: Vault.encrypt(@secret, name)
    })

    name
  end

  describe "put/2" do
    test "stores the value encrypted under its name, with the feature that needs it" do
      assert Credentials.put("fixture_feed", @secret) == :ok

      assert [%Credential{name: "fixture_feed", feature: "fixture_core", value: encrypted}] =
               Repo.all(Credential)

      refute encrypted =~ @secret
      assert Vault.decrypt(encrypted, "fixture_feed") == {:ok, @secret}
    end

    test "replaces a stored value in its row" do
      :ok = Credentials.put("fixture_feed", "old")
      old = stored("fixture_feed")

      assert Credentials.put("fixture_feed", "new") == :ok

      assert CredentialStore.value("fixture_feed") == {:ok, "new"}
      assert [new] = Repo.all(Credential)
      assert {new.id, new.inserted_at} == {old.id, old.inserted_at}
      assert DateTime.after?(new.updated_at, old.updated_at)
    end

    test "gives a stored value to the feature that needs it now" do
      Repo.insert!(%Credential{name: "fixture_feed", feature: "fixture_old", value: <<0>>})

      :ok = Credentials.put("fixture_feed", @secret)

      assert stored("fixture_feed").feature == "fixture_core"
    end

    test "cuts the white space at both ends of the value, and none inside it" do
      for pasted <- ["s3 cr3t", "  s3 cr3t\t", "s3 cr3t\r\n", "\n\u00A0s3 cr3t\u2003"] do
        :ok = Credentials.put("fixture_feed", pasted)

        assert {pasted, CredentialStore.value("fixture_feed")} == {pasted, {:ok, "s3 cr3t"}}
      end
    end

    test "keeps a long value of several lines and both cases as it is" do
      value =
        "-----BEGIN KEY-----\r\nAbC+/=  xYz e\u0301\n" <>
          String.duplicate("aB3", 2_000) <> "\n--END--"

      :ok = Credentials.put("fixture_feed", value)

      assert CredentialStore.value("fixture_feed") == {:ok, value}
    end

    test "takes a value that is no text" do
      :ok = Credentials.put("fixture_feed", <<255, 0, 254>>)

      assert CredentialStore.value("fixture_feed") == {:ok, <<255, 0, 254>>}
    end

    test "refuses a value with nothing but white space, and keeps the stored one" do
      :ok = Credentials.put("fixture_feed", @secret)

      for blank <- ["", " ", "\r\n\t", "\u00A0"] do
        assert {blank, Credentials.put("fixture_feed", blank)} == {blank, {:error, :blank}}
      end

      assert CredentialStore.value("fixture_feed") == {:ok, @secret}
    end

    test "refuses a name that no enabled feature declares, and stores nothing" do
      [%{name: disabled}] = Integration.credentials()

      for name <- ["fixture_typo", "", "FIXTURE_FEED", disabled] do
        assert {name, Credentials.put(name, @secret)} == {name, {:error, :undeclared}}
      end

      assert Repo.all(Credential) == []
    end

    test "tells the subscribers the name, and not the value" do
      :ok = Credentials.subscribe()
      :ok = Credentials.put("fixture_feed", @secret)

      assert_received {Credentials, :set, "fixture_feed"}
      refute_received {Credentials, _event, _name}
    end

    @tag :capture_log
    test "answers that the database refused the value, and keeps the stored one" do
      :ok = Credentials.put("fixture_feed", "old")
      CredentialStore.refuse("INSERT")

      assert Credentials.put("fixture_feed", "new") == {:error, :refused_by_database}

      assert CredentialStore.value("fixture_feed") == {:ok, "old"}
    end

    test "answers that the database refused the value when no connection is free, and logs the reason" do
      use_a_database_that_does_not_open()

      {answer, log} = with_log(fn -> Credentials.put("fixture_feed", @secret) end)

      assert answer == {:error, :refused_by_database}
      assert log =~ ~r/the database refused credential "fixture_feed": .*connection not available/
    end

    @tag :capture_log
    test "tells nobody about a value that it did not store" do
      :ok = Credentials.subscribe()
      CredentialStore.refuse("INSERT")

      {:error, :blank} = Credentials.put("fixture_feed", " ")
      {:error, :undeclared} = Credentials.put("fixture_typo", @secret)
      {:error, :refused_by_database} = Credentials.put("fixture_feed", @secret)

      refute_received {Credentials, _event, _name}
    end
  end

  describe "delete/1" do
    test "removes the stored value, and no other" do
      :ok = Credentials.put("fixture_feed", @secret)
      :ok = Credentials.put("fixture_token", "another")

      assert Credentials.delete("fixture_feed") == :ok

      assert [%Credential{name: "fixture_token"}] = Repo.all(Credential)
    end

    test "refuses a name that no enabled feature declares, and keeps its value" do
      name = store_for_a_disabled_feature()

      assert Credentials.delete(name) == {:error, :undeclared}
      assert Credentials.delete("fixture_typo") == {:error, :undeclared}

      assert [%Credential{name: ^name}] = Repo.all(Credential)
    end

    test "tells the subscribers the name" do
      :ok = Credentials.put("fixture_feed", @secret)
      :ok = Credentials.subscribe()

      :ok = Credentials.delete("fixture_feed")

      assert_received {Credentials, :deleted, "fixture_feed"}
    end

    test "answers that the database refused it, keeps the value and tells nobody" do
      :ok = Credentials.put("fixture_feed", @secret)
      :ok = Credentials.subscribe()
      CredentialStore.refuse("DELETE")

      {answer, log} = with_log(fn -> Credentials.delete("fixture_feed") end)

      assert answer == {:error, :refused_by_database}
      assert log =~ ~s(the database refused credential "fixture_feed": refused by the test)
      assert CredentialStore.value("fixture_feed") == {:ok, @secret}
      refute_received {Credentials, _event, _name}
    end

    test "answers that the database refused it when no connection is free, and logs the reason" do
      use_a_database_that_does_not_open()

      {answer, log} = with_log(fn -> Credentials.delete("fixture_feed") end)

      assert answer == {:error, :refused_by_database}
      assert log =~ ~r/the database refused credential "fixture_feed": .*connection not available/
    end

    test "answers :ok when nothing is stored, and tells nobody" do
      :ok = Credentials.subscribe()

      assert Credentials.delete("fixture_feed") == :ok

      refute_received {Credentials, _event, _name}
    end
  end

  describe "fetch/1" do
    test "says that a declared credential is missing" do
      assert Credentials.fetch("fixture_feed") == {:error, :missing}
    end

    test "says that a value does not decrypt after the vault key changed" do
      :ok = Credentials.put("fixture_feed", @secret)
      change_vault_key()

      assert Credentials.fetch("fixture_feed") == {:error, :undecryptable}
    end

    test "says that a value does not decrypt when it was moved to another name" do
      :ok = Credentials.put("fixture_feed", @secret)
      Repo.update_all(Credential, set: [name: "fixture_token"])

      assert Credentials.fetch("fixture_token") == {:error, :undecryptable}
    end

    test "refuses a name that no enabled feature declares, stored or not" do
      name = store_for_a_disabled_feature()

      assert Credentials.fetch(name) == {:error, :undeclared}
      assert Credentials.fetch("fixture_typo") == {:error, :undeclared}
    end
  end

  describe "the value that fetch/1 and fetch!/1 give" do
    test "is hidden from everything that prints it or calls it by itself" do
      :ok = Credentials.put("fixture_feed", @secret)
      {:ok, fetched} = Credentials.fetch("fixture_feed")

      for value <- [fetched, Credentials.fetch!("fixture_feed")] do
        assert value.(:reveal) == @secret
        refute is_function(value, 0)
        assert_raise FunctionClauseError, fn -> value.(nil) end
        refute inspect(value, structs: false, limit: :infinity) =~ @secret
        refute to_string(:io_lib.format("~0tp", [value])) =~ @secret
      end
    end
  end

  describe "fetch!/1" do
    test "raises with the name and the reason when there is no value to give" do
      assert_raise RuntimeError, ~s(credential "fixture_feed" is missing), fn ->
        Credentials.fetch!("fixture_feed")
      end

      assert_raise RuntimeError, ~s(credential "fixture_typo" is undeclared), fn ->
        Credentials.fetch!("fixture_typo")
      end

      :ok = Credentials.put("fixture_token", @secret)
      change_vault_key()

      assert_raise RuntimeError, ~s(credential "fixture_token" is undecryptable), fn ->
        Credentials.fetch!("fixture_token")
      end
    end
  end

  describe "list/0" do
    test "lists what the enabled features declare, in their order, with the state of each" do
      :ok = Credentials.put("fixture_token", @secret)
      [feed, token] = Core.credentials()

      assert Credentials.list() == [
               Map.merge(feed, %{feature: :fixture_core, status: :missing, updated_at: nil}),
               Map.merge(token, %{
                 feature: :fixture_core,
                 status: :set,
                 updated_at: stored("fixture_token").updated_at
               })
             ]
    end

    test "marks a value that does not decrypt, with the time of its last save" do
      saved_at = ~U[2026-07-01 12:00:00.000000Z]
      [declared, _token] = Core.credentials()
      :ok = Credentials.put("fixture_feed", @secret)
      Repo.update_all(Credential, set: [updated_at: saved_at])
      change_vault_key()

      assert [feed, _token] = Credentials.list()

      assert feed ==
               Map.merge(declared, %{
                 feature: :fixture_core,
                 status: :undecryptable,
                 updated_at: saved_at
               })
    end

    test "gives each of two stored values its own state" do
      :ok = Credentials.put("fixture_feed", @secret)
      Repo.update_all(Credential, set: [value: <<0>>])
      :ok = Credentials.put("fixture_token", @secret)

      assert Enum.map(Credentials.list(), &{&1.name, &1.status}) == [
               {"fixture_feed", :undecryptable},
               {"fixture_token", :set}
             ]
    end

    test "keeps the order in which a feature declares what it needs", context do
      declared = for name <- ["zeta", "alpha"], do: %{name: name, label: name, help: name}
      Process.put(Invalid.CredentialsFromProcess, declared)
      put_install(context, features: [Invalid.CredentialsFromProcess])

      assert Enum.map(Credentials.list(), & &1.name) == ["zeta", "alpha"]
    end

    test "leaves out the stored value of a feature the install leaves disabled, until it is enabled",
         context do
      name = store_for_a_disabled_feature()
      put_install(context, kind: Integration.kind())

      refute name in Enum.map(Credentials.list(), & &1.name)

      put_install(context, features: [PlatformFeature, Core, Integration])

      assert %{name: ^name, feature: :fixture_integration, status: :set} =
               List.last(Credentials.list())

      assert CredentialStore.value(name) == {:ok, @secret}
    end

    test "asks the database once" do
      assert_max_queries(1, fn -> Credentials.list() end)
    end
  end

  describe "a stored value" do
    test "is in no log line at debug level, and neither is a value that the database refuses",
         context do
      put_log_level(context, :debug)

      log =
        capture_log(fn ->
          :ok = Credentials.put("fixture_feed", @secret)
          Credentials.list()
          @secret = Credentials.fetch!("fixture_feed").(:reveal)
          :ok = Credentials.delete("fixture_feed")
          CredentialStore.refuse("INSERT")
          {:error, :refused_by_database} = Credentials.put("fixture_feed", @secret)
        end)

      assert log =~
               ~s([error] the database refused credential "fixture_feed": refused by the test)

      assert log =~ ~s(INSERT INTO "credentials")
      refute log =~ @secret
    end

    test "is not in what inspect shows of its row, encrypted or not" do
      :ok = Credentials.put("fixture_feed", @secret)
      shown = inspect(stored("fixture_feed"), limit: :infinity, printable_limit: :infinity)

      assert shown =~ "fixture_feed"
      refute shown =~ "value"
    end
  end
end
