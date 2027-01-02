defmodule Lanternhall.ReleaseTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias Lanternhall.Release

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    names = ["HOME", "XDG_CONFIG_HOME"]
    previous = for name <- names, do: {name, System.get_env(name)}
    on_exit(fn -> System.put_env(previous) end)
    System.put_env(for name <- names, do: {name, tmp_dir})

    {:ok, dir: Path.join([tmp_dir, "lanternhall", "keys"])}
  end

  describe "setup_keys/0" do
    test "creates the key files, and prints their paths and nothing else", %{dir: dir} do
      output = capture_io(fn -> assert Release.setup_keys() == :ok end)

      assert output == """
             created #{dir}/vault.key
             created #{dir}/secret_key_base
             created #{dir}/cookie
             """

      assert Enum.sort(File.ls!(dir)) == ["cookie", "secret_key_base", "vault.key"]
    end

    test "prints nothing when every key file exists" do
      _created = capture_io(&Release.setup_keys/0)

      assert capture_io(&Release.setup_keys/0) == ""
    end

    test "stops at a bad key file and leaves it as it is", %{dir: dir} do
      _created = capture_io(&Release.setup_keys/0)
      cookie = Path.join(dir, "cookie")
      File.write!(cookie, "n0t-a-key")

      assert_raise RuntimeError, ~r/^lanternhall config: #{cookie} must hold 64/, fn ->
        Release.setup_keys()
      end

      assert File.read!(cookie) == "n0t-a-key"
    end
  end
end
