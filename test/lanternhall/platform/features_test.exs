defmodule Lanternhall.Platform.FeaturesTest do
  use ExUnit.Case, async: true

  alias Lanternhall.Fixtures.Features.{
    Childless,
    Core,
    Integration,
    Invalid,
    Personal,
    Unstartable,
    Work,
    Worker
  }

  alias Lanternhall.Platform.CallLog.PruneWorker
  alias Lanternhall.Platform.{Config, Features, PlatformFeature}
  alias Lanternhall.Platform.Palette.Entry
  alias Phoenix.LiveView

  @registry [PlatformFeature, Core, Personal, Work, Integration]

  @nav_page %{label: "Fixture", path: "/fixture", position: 1, icon: "hero-home"}

  @palette_entry %Entry{
    id: "fixture",
    label: "Fixture",
    group: "Fixtures",
    action: {:navigate, "/fixture"}
  }

  @credential %{name: "fixture", label: "Fixture", help: "From the fixture's account page."}

  defp config(features, feature_config) do
    %Config{
      path: "/home/someone/.config/lanternhall/config.exs",
      kind: :personal,
      port: 4100,
      modules: [],
      time_zone: "Europe/London",
      data_dir: "/home/someone/.local/share/lanternhall",
      features: features,
      feature_config: feature_config
    }
  end

  defp registry_problems(features) do
    assert {:error, errors} = Features.validate(features)
    Enum.map(errors, fn {"the feature registry", problem} -> problem end)
  end

  defp push_navigate_takes?(path) do
    LiveView.push_navigate(%LiveView.Socket{}, to: path)
    true
  rescue
    ArgumentError -> false
  end

  defp start_tree(config) do
    start_supervised!(%{
      id: :tree,
      start: {Supervisor, :start_link, [Features.children(config), [strategy: :one_for_one]]},
      type: :supervisor
    })
  end

  defp feature_pid(sup, id) do
    {_id, pid, :supervisor, _modules} =
      List.keyfind(Supervisor.which_children(sup), {:feature, id}, 0)

    pid
  end

  defp agent_pid(feature_sup) do
    [{Agent, pid, :worker, _}] = Supervisor.which_children(feature_sup)
    pid
  end

  defp agent_state(sup, id), do: sup |> feature_pid(id) |> agent_pid() |> Agent.get(& &1)

  defp kill_and_await(pid) do
    ref = Process.monitor(pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^ref, :process, ^pid, :killed}
  end

  describe "all/0" do
    test "is the :features list from config, which test extends with the fixtures" do
      assert Features.all() == @registry
    end
  end

  describe "validate/1" do
    test "accepts the registry test boots with" do
      assert Features.validate(@registry) == :ok
    end

    test "refuses callbacks that return the wrong shape, without crashing" do
      assert registry_problems([Core, Invalid.BadShapes]) == [
               ~s(has Lanternhall.Fixtures.Features.Invalid.BadShapes.id/0 return "fixture_bad_shapes"; it must be an atom other than nil, true or false),
               "has Lanternhall.Fixtures.Features.Invalid.BadShapes.kind/0 return :home; it must be :core, :personal or :work",
               "has Lanternhall.Fixtures.Features.Invalid.BadShapes.depends_on/0 return :fixture_core; it must be a list of feature ids",
               "has Lanternhall.Fixtures.Features.Invalid.BadShapes.config_keys/0 return [fixture_bad: :not_a_function]; it must be a list of {key, validator} pairs, each key an atom listed once and each validator a 1-arity function"
             ]
    end

    test "refuses nil, true and false as a feature id" do
      assert registry_problems([Invalid.NilId, Invalid.TrueId, Invalid.FalseId]) == [
               "has Lanternhall.Fixtures.Features.Invalid.NilId.id/0 return nil; it must be an atom other than nil, true or false",
               "has Lanternhall.Fixtures.Features.Invalid.TrueId.id/0 return true; it must be an atom other than nil, true or false",
               "has Lanternhall.Fixtures.Features.Invalid.FalseId.id/0 return false; it must be an atom other than nil, true or false"
             ]
    end

    test "refuses a config key listed without its validator" do
      assert registry_problems([Invalid.BareConfigKey]) == [
               "has Lanternhall.Fixtures.Features.Invalid.BareConfigKey.config_keys/0 return [:fixture_bare]; it must be a list of {key, validator} pairs, each key an atom listed once and each validator a 1-arity function"
             ]
    end

    test "refuses a config key that one feature lists twice" do
      assert registry_problems([Invalid.KeyTwice]) == [
               "has Lanternhall.Fixtures.Features.Invalid.KeyTwice.config_keys/0 return [fixture_twice: &Lanternhall.Fixtures.Features.Invalid.KeyTwice.first/1, fixture_twice: &Lanternhall.Fixtures.Features.Invalid.KeyTwice.second/1]; it must be a list of {key, validator} pairs, each key an atom listed once and each validator a 1-arity function"
             ]
    end

    test "refuses improper lists from depends_on/0 and config_keys/0" do
      assert [depends_on, config_keys] = registry_problems([Invalid.ImproperLists])
      assert depends_on =~ "depends_on/0 return [:fixture_core | :tail]; it must be a list"
      assert config_keys =~ "config_keys/0 return [{:fixture_x, &Function.identity/1} | :tail]"
    end

    test "accepts nav pages of the shape the behaviour names" do
      Process.put(Invalid.NavPagesFromProcess, [@nav_page])

      assert Features.validate([Invalid.NavPagesFromProcess]) == :ok
    end

    for {why, pages} <- [
          {"that are no list", @nav_page},
          {"in an improper list", [@nav_page | :tail]},
          {"with an entry that is no map", ["/fixture"]},
          {"without an icon", [Map.delete(@nav_page, :icon)]},
          {"with a key the behaviour does not name", [Map.put(@nav_page, :key, "1")]},
          {"with an empty label", [%{@nav_page | label: ""}]},
          {"with a label that is no string", [%{@nav_page | label: :fixture}]},
          {"with a path that does not start with a slash", [%{@nav_page | path: "fixture"}]},
          {"with a path that is no string", [%{@nav_page | path: nil}]},
          {"with a path that starts with two slashes", [%{@nav_page | path: "//fixture"}]},
          {"with a path that holds a backslash", [%{@nav_page | path: "/\\fixture"}]},
          {"with a path that holds a tab after a slash", [%{@nav_page | path: "/\t/fixture"}]},
          {"with a path that holds an encoded tab after a slash",
           [%{@nav_page | path: "/%09/fixture"}]},
          {"with a path that holds a line feed", [%{@nav_page | path: "/fix\nture"}]},
          {"with a path that holds a carriage return", [%{@nav_page | path: "/fix\rture"}]},
          {"with position 0", [%{@nav_page | position: 0}]},
          {"with a position that is no integer", [%{@nav_page | position: 1.5}]},
          {"with an icon outside heroicons", [%{@nav_page | icon: "home"}]},
          {"with an icon that is no string", [%{@nav_page | icon: nil}]}
        ] do
      test "refuses nav pages #{why}" do
        pages = unquote(Macro.escape(pages))
        Process.put(Invalid.NavPagesFromProcess, pages)

        assert registry_problems([Invalid.NavPagesFromProcess]) == [
                 "has Lanternhall.Fixtures.Features.Invalid.NavPagesFromProcess.nav_pages/0 return " <>
                   inspect(pages) <>
                   "; it must be a list of maps with exactly the keys label, path, position and icon: " <>
                   ~s(a non-empty string, a path of this app \(one "/" at its start, no backslash, no tab or %09 after a "/", no line break\), a positive integer and a string that starts with "hero-")
               ]
      end
    end

    test "takes exactly the nav and palette paths that LiveView's push_navigate takes" do
      pieces = ["/", "\\", "\t", "%09", "\n", "\r", "fixture", "?q=1", " "]

      for first <- pieces, second <- pieces, third <- pieces, path = first <> second <> third do
        taken? = push_navigate_takes?(path)
        Process.put(Invalid.NavPagesFromProcess, [%{@nav_page | path: path}])

        Process.put(Invalid.PaletteEntriesFromProcess, [
          %{@palette_entry | action: {:navigate, path}}
        ])

        assert {path, Features.validate([Invalid.NavPagesFromProcess]) == :ok} == {path, taken?}

        assert {path, Features.validate([Invalid.PaletteEntriesFromProcess]) == :ok} ==
                 {path, taken?}
      end
    end

    test "accepts palette entries of the shape the behaviour names" do
      Process.put(Invalid.PaletteEntriesFromProcess, [
        @palette_entry,
        %{@palette_entry | id: "greet", keywords: ["hello"], action: {:event, :fixture, "greet"}}
      ])

      assert Features.validate([Invalid.PaletteEntriesFromProcess]) == :ok
    end

    for {why, entries} <- [
          {"that are no list", @palette_entry},
          {"in an improper list", [@palette_entry | :tail]},
          {"with an entry that is no palette entry", [Map.from_struct(@palette_entry)]},
          {"with an id listed twice", [@palette_entry, %{@palette_entry | label: "Other"}]},
          {"with an empty id", [%{@palette_entry | id: ""}]},
          {"with an id that is no string", [%{@palette_entry | id: :fixture}]},
          {"with an empty label", [%{@palette_entry | label: ""}]},
          {"with a label that is no string", [%{@palette_entry | label: nil}]},
          {"with an empty group", [%{@palette_entry | group: ""}]},
          {"with a group that is no string", [%{@palette_entry | group: :fixtures}]},
          {"with keywords that are no list", [%{@palette_entry | keywords: "fixture"}]},
          {"with keywords in an improper list", [%{@palette_entry | keywords: ["a" | "b"]}]},
          {"with a keyword that is no string", [%{@palette_entry | keywords: [:fixture]}]},
          {"with a path that does not start with a slash",
           [%{@palette_entry | action: {:navigate, "fixture"}}]},
          {"with a path that is no string", [%{@palette_entry | action: {:navigate, nil}}]},
          {"with a path that starts with two slashes",
           [%{@palette_entry | action: {:navigate, "//fixture"}}]},
          {"with a path that holds a backslash",
           [%{@palette_entry | action: {:navigate, "/\\fixture"}}]},
          {"with a path that holds a tab after a slash",
           [%{@palette_entry | action: {:navigate, "/\t/fixture"}}]},
          {"with a path that holds an encoded tab after a slash",
           [%{@palette_entry | action: {:navigate, "/%09/fixture"}}]},
          {"with a path that holds a line feed",
           [%{@palette_entry | action: {:navigate, "/fix\nture"}}]},
          {"with a path that holds a carriage return",
           [%{@palette_entry | action: {:navigate, "/fix\rture"}}]},
          {"with an event of a feature id that is no atom",
           [%{@palette_entry | action: {:event, "fixture", "greet"}}]},
          {"with an event without a name", [%{@palette_entry | action: {:event, :fixture, ""}}]},
          {"with an event whose name is no string",
           [%{@palette_entry | action: {:event, :fixture, :greet}}]},
          {"with an action the behaviour does not name",
           [%{@palette_entry | action: {:open, "/fixture"}}]}
        ] do
      test "refuses palette entries #{why}" do
        entries = unquote(Macro.escape(entries))
        Process.put(Invalid.PaletteEntriesFromProcess, entries)

        assert registry_problems([Invalid.PaletteEntriesFromProcess]) == [
                 "has Lanternhall.Fixtures.Features.Invalid.PaletteEntriesFromProcess.palette_entries/0 return " <>
                   inspect(entries) <>
                   "; it must be a list of %Lanternhall.Platform.Palette.Entry{} structs, each id listed once: " <>
                   "id, label and group non-empty strings, keywords a list of strings, and action " <>
                   ~s({:navigate, path} with a path of this app \(one "/" at its start, no backslash, no tab or %09 after a "/", no line break\) or {:event, feature id, name} with a non-empty string name)
               ]
      end
    end

    test "accepts credentials of the shape the behaviour names" do
      for name <- ["a", "fixture", "fixture_2", "a__"] do
        Process.put(Invalid.CredentialsFromProcess, [
          @credential,
          %{@credential | name: name <> "_b"}
        ])

        assert {name, Features.validate([Invalid.CredentialsFromProcess])} == {name, :ok}
      end
    end

    for {why, credentials} <- [
          {"that are no list", @credential},
          {"in an improper list", [@credential | :tail]},
          {"with an entry that is no map", ["fixture"]},
          {"without a help text", [Map.delete(@credential, :help)]},
          {"with a key the behaviour does not name", [Map.put(@credential, :value, "s3cr3t")]},
          {"with a name listed twice", [@credential, %{@credential | label: "Other"}]},
          {"with an empty name", [%{@credential | name: ""}]},
          {"with a name that is no string", [%{@credential | name: :fixture}]},
          {"with a name that starts with a digit", [%{@credential | name: "2_fixture"}]},
          {"with a name that starts with an underscore", [%{@credential | name: "_fixture"}]},
          {"with a name that holds an upper-case letter", [%{@credential | name: "fixtureFeed"}]},
          {"with a name that holds a letter with an accent", [%{@credential | name: "clé"}]},
          {"with a name that holds a dash", [%{@credential | name: "fixture-feed"}]},
          {"with a name that holds a space", [%{@credential | name: "fixture feed"}]},
          {"with a name that ends in a line break", [%{@credential | name: "fixture\n"}]},
          {"with an empty label", [%{@credential | label: ""}]},
          {"with a label that is no string", [%{@credential | label: nil}]},
          {"with an empty help text", [%{@credential | help: ""}]},
          {"with a help text that is no string", [%{@credential | help: :fixture}]}
        ] do
      test "refuses credentials #{why}" do
        credentials = unquote(Macro.escape(credentials))
        Process.put(Invalid.CredentialsFromProcess, credentials)

        assert registry_problems([Invalid.CredentialsFromProcess]) == [
                 "has Lanternhall.Fixtures.Features.Invalid.CredentialsFromProcess.credentials/0 return " <>
                   inspect(credentials) <>
                   "; it must be a list of maps with exactly the keys name, label and help, each name listed once: " <>
                   "a name that starts with a letter a-z and holds a-z, 0-9 and _ alone, and two non-empty strings"
               ]
      end
    end

    test "refuses a module that does not implement the behaviour" do
      assert registry_problems([PlatformFeature, String, :no_such_module]) == [
               "lists String, which does not implement Lanternhall.Platform.Feature",
               "lists :no_such_module, which does not implement Lanternhall.Platform.Feature"
             ]
    end

    test "refuses a duplicated id, naming both modules" do
      assert registry_problems([Core, Invalid.DuplicateCore]) == [
               "gives id :fixture_core to Lanternhall.Fixtures.Features.Core and Lanternhall.Fixtures.Features.Invalid.DuplicateCore"
             ]
    end

    test "refuses an id given three times in one line, naming every module" do
      assert registry_problems([Core, Invalid.DuplicateCore, Core]) == [
               "gives id :fixture_core to Lanternhall.Fixtures.Features.Core, Lanternhall.Fixtures.Features.Invalid.DuplicateCore and Lanternhall.Fixtures.Features.Core"
             ]
    end

    test "refuses two duplicated ids in registry order" do
      core =
        "gives id :fixture_core to Lanternhall.Fixtures.Features.Core and Lanternhall.Fixtures.Features.Core"

      personal =
        "gives id :fixture_personal to Lanternhall.Fixtures.Features.Personal and Lanternhall.Fixtures.Features.Personal"

      assert registry_problems([Core, Core, Personal, Personal]) == [core, personal]
      assert registry_problems([Personal, Personal, Core, Core]) == [personal, core]
    end

    test "refuses a dependency on an id no feature has" do
      assert registry_problems([Core, Invalid.UnknownDependency]) == [
               "has :fixture_orphan depend on :fixture_missing, which is not a feature"
             ]
    end

    test "refuses a dependency on an optional feature of another kind" do
      assert registry_problems([Core, Personal, Invalid.CoreOnOptional]) == [
               "has :core feature :fixture_core_on_optional depend on :personal feature :fixture_personal; a feature may depend only on :core features and features of its own kind"
             ]
    end

    test "refuses a dependency of an optional feature on one of the other kind" do
      assert registry_problems([Core, Integration, Work, Invalid.PersonalOnWork]) == [
               "has :personal feature :fixture_personal_on_work depend on :work feature :fixture_work; a feature may depend only on :core features and features of its own kind"
             ]
    end

    test "refuses a dependency cycle, naming the path" do
      registry = [PlatformFeature, Core, Invalid.CycleA, Invalid.CycleB, Invalid.CycleC]

      assert registry_problems(registry) == [
               "has a dependency cycle: :fixture_cycle_a -> :fixture_cycle_b -> :fixture_cycle_c -> :fixture_cycle_a"
             ]
    end

    test "refuses a feature that depends on itself, naming it at both ends of the cycle" do
      assert registry_problems([Core, Invalid.SelfDependency]) == [
               "has a dependency cycle: :fixture_self_dependency -> :fixture_self_dependency"
             ]
    end

    test "refuses a config key that platform or another feature already owns" do
      assert registry_problems([Core, Personal, Invalid.KeyClash]) == [
               "has :fixture_key_clash claim config key :port, which platform owns",
               "has :fixture_key_clash claim config key :fixture_greeting, which :fixture_personal owns"
             ]
    end

    test "refuses a credential that another feature already owns" do
      Process.put(Invalid.CredentialsFromProcess, [
        @credential,
        %{@credential | name: "fixture_token"}
      ])

      assert registry_problems([Core, Personal, Invalid.CredentialsFromProcess]) == [
               ~s(has :fixture_credentials_from_process claim credential "fixture_token", which :fixture_core owns)
             ]
    end
  end

  describe "resolve/3" do
    test "enables every :core feature plus the listed modules, in registry order" do
      assert Features.resolve(@registry, :work, [:fixture_work, :fixture_integration]) ==
               {:ok, [PlatformFeature, Core, Work, Integration]}

      assert Features.resolve(@registry, :personal, []) == {:ok, [PlatformFeature, Core]}
    end

    test "refuses an unknown module" do
      assert Features.resolve(@registry, :personal, [:habits]) ==
               {:error, [{:modules, "contains :habits, which is not a known module"}]}
    end

    test "refuses a core module, which is always enabled" do
      assert Features.resolve(@registry, :personal, [:fixture_core]) ==
               {:error,
                [{:modules, "contains :fixture_core, which is a core module and always enabled"}]}
    end

    test "refuses a module on the wrong kind of install" do
      assert Features.resolve(@registry, :personal, [:fixture_work]) ==
               {:error,
                [
                  {:modules,
                   "contains :fixture_work, which is not allowed on a :personal install"}
                ]}
    end

    test "refuses a module whose dependency is not enabled" do
      assert Features.resolve(@registry, :work, [:fixture_work]) ==
               {:error,
                [
                  {:modules,
                   "contains :fixture_work, which depends on :fixture_integration, which is not enabled"}
                ]}
    end

    test "reports every problem at once, in the order listed" do
      assert {:error, [{:modules, first}, {:modules, second}]} =
               Features.resolve(@registry, :work, [:habits, :fixture_personal])

      assert first =~ ":habits"
      assert second =~ ":fixture_personal"
    end
  end

  describe "children/1" do
    test "gives each enabled feature with children its own supervisor" do
      config = config([PlatformFeature, Core], %{fixture_level: 3})

      assert [
               %{
                 id: {:feature, :fixture_core},
                 start: {Features, :start_feature, [:fixture_core, [{Agent, state}]]},
                 type: :supervisor,
                 restart: :transient
               }
             ] = Features.children(config)

      assert state.() == 3
    end

    test "hands each feature the validated config" do
      config = config([Personal], %{fixture_greeting: "hello"})

      assert [%{start: {Features, :start_feature, [:fixture_personal, [{Agent, state}]]}}] =
               Features.children(config)

      assert state.() == "hello"
    end

    test "gives no supervisor to a feature whose children/1 returns none" do
      registry = [Childless, Core]
      assert Features.validate(registry) == :ok

      assert [%{id: {:feature, :fixture_core}}] =
               Features.children(config(registry, %{fixture_level: 3}))
    end

    test "starts features whose children share a child id" do
      config = config([Core, Personal], %{fixture_level: 3, fixture_greeting: "hello"})
      sup = start_tree(config)

      assert [Core, Personal] |> Enum.map(&agent_state(sup, &1.id())) == [3, "hello"]
    end

    test "stops a feature whose child keeps crashing and leaves the others running" do
      config = config([Core, Personal], %{fixture_level: 3, fixture_greeting: "hello"})
      sup = start_tree(config)
      feature_sup = feature_pid(sup, :fixture_core)
      ref = Process.monitor(feature_sup)

      # The default restart intensity allows 3 restarts in 5 seconds; the 4th crash ends it.
      ExUnit.CaptureLog.capture_log(fn ->
        for _ <- 1..4, do: kill_and_await(agent_pid(feature_sup))
        assert_receive {:DOWN, ^ref, :process, ^feature_sup, :shutdown}
      end)

      assert feature_pid(sup, :fixture_core) == :undefined
      assert agent_state(sup, :fixture_personal) == "hello"
    end

    test "leaves a feature whose child fails to start stopped, logs it and starts the others" do
      registry = [Unstartable, Core]
      assert Features.validate(registry) == :ok

      {sup, log} =
        ExUnit.CaptureLog.with_log(fn -> start_tree(config(registry, %{fixture_level: 3})) end)

      assert feature_pid(sup, :fixture_unstartable) == :undefined
      assert agent_state(sup, :fixture_core) == 3
      assert log =~ "feature :fixture_unstartable failed to start and is left stopped"
      assert log =~ "fixture child cannot start"
    end
  end

  describe "the running app" do
    test "supervises enabled features and not disabled ones" do
      ids =
        for {id, _pid, _type, _modules} <- Supervisor.which_children(Lanternhall.Supervisor),
            do: id

      assert {:feature, :fixture_core} in ids
      refute {:feature, :fixture_personal} in ids
    end

    test "boots with the test install's enabled set" do
      assert Config.get().features == [PlatformFeature, Core]
    end
  end

  describe "enabled_ids/0" do
    test "names the enabled set stored at boot, in its order" do
      assert Features.enabled_ids() == [:platform, :fixture_core]
    end
  end

  describe "nav_pages/0" do
    test "lists the enabled features' pages by position, whatever the registry order" do
      assert Enum.map(Features.nav_pages(), &{&1.position, &1.label, &1.path}) == [
               {10, "Landing", "/"},
               {30, "Fixture core", "/fixtures/core"},
               {1000, "Settings", "/settings"}
             ]
    end

    test "leaves out the pages of a feature the install leaves disabled" do
      [personal] = Personal.nav_pages()

      refute personal in Features.nav_pages()
    end
  end

  describe "palette_entries/0" do
    test "lists the enabled features' entries in registry order" do
      assert Enum.map(Features.palette_entries(), &{&1.group, &1.label, &1.action}) == [
               {"Settings", "Credentials", {:navigate, "/settings/credentials"}},
               {"Settings", "Call log", {:navigate, "/settings/call-log"}},
               {"Theme", "Theme: dark", {:event, :platform, "theme-dark"}},
               {"Theme", "Theme: light", {:event, :platform, "theme-light"}},
               {"Theme", "Theme: system", {:event, :platform, "theme-system"}},
               {"Fixtures", "Fixture fields", {:navigate, "/fixtures/core/fields"}}
             ]
    end

    test "leaves out the entries of a feature the install leaves disabled" do
      [personal] = Personal.palette_entries()

      refute personal in Features.palette_entries()
    end
  end

  describe "palette_search/1" do
    test "lists what the enabled features that search find for the query, in registry order" do
      assert Enum.map(Features.palette_search("la"), &{&1.group, &1.label, &1.action}) == [
               {"Fixture finds", "Lab", {:navigate, "/fixtures/core/fields"}},
               {"Fixture finds", "Lantern", {:navigate, "/fixtures/core/fields"}},
               {"Fixture finds", "Oak lab", {:navigate, "/fixtures/core/fields"}},
               {"Fixture finds", "Flagpole", {:navigate, "/fixtures/core/fields"}}
             ]
    end

    test "leaves out what a feature the install leaves disabled finds" do
      [personal] = Personal.palette_search("la")

      refute personal in Features.palette_search("la")
    end
  end

  describe "allowed_hosts/0" do
    test "lists the hosts that the enabled features call" do
      assert Features.allowed_hosts() == [
               "api.fixture-core.test",
               "api.fixture-core.test:8443",
               "localhost:4010",
               "127.0.0.1:4010",
               "localhost:#{LanternhallWeb.Endpoint.config(:http)[:port]}"
             ]
    end

    test "leaves out the hosts of a feature the install leaves disabled" do
      [host] = Integration.allowed_hosts(Config.get())

      refute host in Features.allowed_hosts()
    end
  end

  describe "credentials/0" do
    test "lists what the enabled features declare, each with the feature that needs it" do
      assert Enum.map(Features.credentials(), &{&1.name, &1.label, &1.feature}) == [
               {"fixture_feed", "Fixture feed", :fixture_core},
               {"fixture_token", "Fixture token", :fixture_core}
             ]
    end

    test "leaves out the credentials of a feature the install leaves disabled" do
      [credential] = Integration.credentials()

      refute credential.name in Enum.map(Features.credentials(), & &1.name)
    end
  end

  describe "cron/1" do
    test "lists the cron entries of the enabled features, each given the validated config" do
      config = config([PlatformFeature, Core], %{fixture_level: 3})

      assert Features.cron(config) == [
               {"15 * * * *", PruneWorker},
               {"@daily", Worker, args: %{level: 3}}
             ]
    end

    test "leaves out the entries of a feature the install leaves disabled" do
      [entry] = Integration.cron(Config.get())

      refute entry in Features.cron(Config.get())

      assert [{_schedule, PruneWorker}, {"@daily", Worker, _options}] =
               Features.cron(Config.get())
    end
  end

  describe "enabled?/1" do
    test "is true for a feature in the enabled set stored at boot" do
      assert Features.enabled?(:fixture_core)
    end

    test "is false for a known feature the install leaves disabled" do
      refute Features.enabled?(:fixture_personal)
    end

    test "raises for an id no feature has, so a mistyped route gate fails loudly" do
      assert_raise ArgumentError, "no feature has id :fixture_typo", fn ->
        Features.enabled?(:fixture_typo)
      end
    end
  end

  describe "the composition root" do
    test "is the only place that names a feature module; compiled app code never does" do
      features = Features.all()

      ebin = Application.app_dir(:lanternhall, "ebin")

      # Read the .beam files on disk: under `mix test --cover` loaded modules have none.
      for module <- Application.spec(:lanternhall, :modules), module not in features do
        beam = to_charlist(Path.join(ebin, "#{module}.beam"))
        {:ok, {^module, [atoms: atoms]}} = :beam_lib.chunks(beam, [:atoms])
        named = for {_index, atom} <- atoms, atom in features, do: atom

        assert named == [],
               "#{inspect(module)} names #{inspect(named)}; read the registry instead"
      end
    end
  end
end
