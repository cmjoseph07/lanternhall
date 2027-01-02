defmodule Lanternhall.Platform.KeysTest do
  use ExUnit.Case, async: true

  alias Lanternhall.Platform.Keys

  @moduletag :tmp_dir

  @files ["vault.key", "secret_key_base", "cookie"]
  @digits String.duplicate("0123456789abcdef", 4)
  @bytes Base.decode16!(@digits, case: :lower)
  @setup "run bin/lanternhall eval 'Lanternhall.Release.setup_keys()'"

  setup %{tmp_dir: tmp_dir} do
    {:ok, env: %{"XDG_CONFIG_HOME" => tmp_dir}, dir: Path.join([tmp_dir, "lanternhall", "keys"])}
  end

  defp write_keys(dir) do
    File.mkdir_p!(dir)
    File.chmod!(dir, 0o700)
    for file <- @files, do: write_key(Path.join(dir, file), @digits <> "\n")
  end

  defp write_key(path, content, mode \\ 0o600) do
    File.write!(path, content)
    File.chmod!(path, mode)
    path
  end

  defp mode(path), do: Bitwise.band(File.stat!(path).mode, 0o777)

  defp problems(env) do
    error = assert_raise RuntimeError, fn -> Keys.load!(env) end
    String.split(Exception.message(error), "\n")
  end

  defp create_missing_while(env, look) do
    fn -> Keys.create_missing!(env) end |> Task.async() |> look_until_it_ends(look)
  end

  defp look_until_it_ends(run, look) do
    look.()

    case Task.yield(run, 0) do
      {:ok, created} -> created
      nil -> look_until_it_ends(run, look)
    end
  end

  describe "load!/1" do
    test "reads the vault key as bytes and the other two as written", %{env: env, dir: dir} do
      write_keys(dir)

      assert Keys.load!(env) == %{vault: @bytes, secret_key_base: @digits, cookie: @digits}
    end

    test "takes a key typed in again: capital digits, no line break", %{env: env, dir: dir} do
      write_keys(dir)
      for file <- @files, do: write_key(Path.join(dir, file), String.upcase(@digits))

      assert %{vault: @bytes} = Keys.load!(env)
    end

    test "takes files and a folder that are stricter than they must be", %{env: env, dir: dir} do
      for path <- write_keys(dir), do: File.chmod!(path, 0o400)
      File.chmod!(dir, 0o500)
      on_exit(fn -> File.chmod!(dir, 0o700) end)

      assert %{vault: @bytes} = Keys.load!(env)
    end

    for file <- @files do
      test "stops without #{file}", %{env: env, dir: dir} do
        write_keys(dir)
        path = Path.join(dir, unquote(file))
        File.rm!(path)

        assert problems(env) == ["lanternhall config: #{path} does not exist; #{@setup}"]
      end

      test "stops when it may not read #{file}", %{env: env, dir: dir} do
        write_keys(dir)
        path = Path.join(dir, unquote(file))
        File.chmod!(path, 0o000)

        assert problems(env) == [
                 "lanternhall config: #{path} could not be read: permission denied"
               ]
      end

      test "stops when others may read #{file}", %{env: env, dir: dir} do
        write_keys(dir)
        path = Path.join(dir, unquote(file))
        File.chmod!(path, 0o644)

        assert problems(env) == [
                 "lanternhall config: #{path} must have mode 0600 or stricter, got 0644"
               ]
      end

      test "stops when #{file} is damaged, and does not show it", %{env: env, dir: dir} do
        write_keys(dir)
        path = write_key(Path.join(dir, unquote(file)), "n0t-a-key")

        assert problems(env) == [
                 "lanternhall config: #{path} must hold 64 hexadecimal digits and nothing else"
               ]
      end
    end

    test "stops at every mode that is looser than 0600", %{env: env, dir: dir} do
      [path | _] = write_keys(dir)

      for mode <- [0o444, 0o700, 0o640, 0o620, 0o610, 0o604, 0o602, 0o601] do
        File.chmod!(path, mode)
        assert [problem] = problems(env)
        assert problem =~ "must have mode 0600 or stricter"
      end
    end

    test "stops at every folder that is looser than 0700", %{env: env, dir: dir} do
      write_keys(dir)
      on_exit(fn -> File.chmod!(dir, 0o700) end)

      for mode <- [0o555, 0o740, 0o720, 0o710, 0o704, 0o702, 0o701] do
        File.chmod!(dir, mode)
        got = "0" <> Integer.to_string(mode, 8)

        assert problems(env) == [
                 "lanternhall config: #{dir} must have mode 0700 or stricter, got #{got}"
               ]
      end
    end

    test "stops at any content but 64 digits and one line break", %{env: env, dir: dir} do
      [path | _] = write_keys(dir)

      for content <- [
            "",
            "\n",
            binary_part(@digits, 0, 63),
            @digits <> "0",
            @digits <> "\n\n",
            @digits <> "\r\n",
            " " <> @digits,
            "\n" <> @digits,
            String.replace(@digits, "f", "g"),
            @digits <> "\n" <> @digits,
            @bytes,
            <<0xFF>> <> @digits
          ] do
        write_key(path, content)
        assert [problem] = problems(env)
        assert problem =~ "must hold 64 hexadecimal digits"
      end
    end

    test "names every problem at once, one per line", %{env: env, dir: dir} do
      [vault, secret_key_base, cookie] = write_keys(dir)
      File.chmod!(dir, 0o755)
      File.rm!(vault)
      File.chmod!(secret_key_base, 0o640)
      write_key(cookie, "")

      assert problems(env) == [
               "lanternhall config: #{dir} must have mode 0700 or stricter, got 0755",
               "lanternhall config: #{vault} does not exist; #{@setup}",
               "lanternhall config: #{secret_key_base} must have mode 0600 or stricter, got 0640",
               "lanternhall config: #{cookie} must hold 64 hexadecimal digits and nothing else"
             ]
    end

    test "names every file when there is no folder yet", %{env: env, dir: dir} do
      assert problems(env) ==
               Enum.map(
                 @files,
                 &"lanternhall config: #{Path.join(dir, &1)} does not exist; #{@setup}"
               )
    end

    test "stops when no variable says where the folder is" do
      assert problems(%{"LANTERNHALL_CONFIG" => "/etc/lh.exs"}) == [
               "lanternhall config: HOME must be set, or XDG_CONFIG_HOME to an absolute path"
             ]
    end
  end

  describe "create_missing!/1" do
    test "writes three keys for the owner alone", %{env: env, dir: dir} do
      assert Keys.create_missing!(env) == Enum.map(@files, &Path.join(dir, &1))

      assert mode(dir) == 0o700
      assert Enum.sort(File.ls!(dir)) == Enum.sort(@files)
      for file <- @files, do: assert(mode(Path.join(dir, file)) == 0o600)
    end

    test "writes another random key into each file", %{env: env} do
      keys = for path <- Keys.create_missing!(env), do: File.read!(path)

      assert Enum.all?(keys, &(&1 =~ ~r/\A[0-9a-f]{64}\n\z/))
      assert Enum.uniq(keys) == keys

      for key <- keys do
        bytes = key |> String.trim() |> Base.decode16!(case: :lower) |> :binary.bin_to_list()
        assert length(Enum.uniq(bytes)) > 16
      end
    end

    test "writes other keys each time, whatever the seed of :rand", %{env: env, dir: dir} do
      [first, second] =
        for _ <- 1..2 do
          File.rm_rf!(dir)
          :rand.seed(:exsss, {1, 2, 3})
          for path <- Keys.create_missing!(env), do: File.read!(path)
        end

      assert first -- second == first
    end

    test "writes keys that load!/1 takes", %{env: env, dir: dir} do
      Keys.create_missing!(env)
      [vault, secret_key_base, cookie] = for file <- @files, do: File.read!(Path.join(dir, file))

      keys = Keys.load!(env)

      assert Base.encode16(keys.vault, case: :lower) <> "\n" == vault
      assert keys.secret_key_base <> "\n" == secret_key_base
      assert keys.cookie <> "\n" == cookie
    end

    test "leaves a file that exists as it is, even a bad one", %{env: env, dir: dir} do
      File.mkdir_p!(dir)
      path = write_key(Path.join(dir, "secret_key_base"), "n0t-a-key", 0o644)
      File.touch!(path, 0)
      before = File.stat!(path)

      assert Keys.create_missing!(env) == [Path.join(dir, "vault.key"), Path.join(dir, "cookie")]

      assert File.read!(path) == "n0t-a-key"
      assert %{File.stat!(path) | atime: before.atime} == before
    end

    test "writes nothing the second time", %{env: env, dir: dir} do
      paths = Keys.create_missing!(env)
      keys = Enum.map(paths, &File.read!/1)

      look = fn -> assert Enum.sort(File.ls!(dir)) == Enum.sort(@files) end

      assert create_missing_while(env, look) == []
      assert Enum.map(paths, &File.read!/1) == keys
    end

    test "writes each key once when several runs meet", %{env: env, dir: dir} do
      runs = for _ <- 1..8, do: Task.async(fn -> Keys.create_missing!(env) end)
      created = runs |> Task.await_many() |> Enum.concat()

      assert Enum.sort(created) == Path.wildcard(Path.join(dir, "*"))
    end

    test "shows no key file before it is whole and closed to others", %{env: env, dir: dir} do
      paths = Enum.map(@files, &Path.join(dir, &1))

      look = fn ->
        for path <- paths, {:ok, %{size: size, mode: mode}} <- [File.stat(path)] do
          assert {path, size, Bitwise.band(mode, 0o777)} == {path, 65, 0o600}
        end
      end

      for _round <- 1..20 do
        assert create_missing_while(env, look) == paths
        File.rm_rf!(dir)
      end
    end

    test "writes nothing beside the keys folder, not even for a moment", %{env: env, dir: dir} do
      beside = dir |> Path.dirname() |> Path.join("*")
      look = fn -> assert Path.wildcard(beside, match_dot: true) -- [dir] == [] end

      for _round <- 1..20 do
        create_missing_while(env, look)
        File.rm_rf!(dir)
      end
    end

    test "does not write through a link that leads nowhere", %{env: env, dir: dir} do
      File.mkdir_p!(dir)
      target = Path.join(dir, "elsewhere")
      File.ln_s!(target, Path.join(dir, "cookie"))

      refute Path.join(dir, "cookie") in Keys.create_missing!(env)
      refute File.exists?(target)
    end

    test "closes a folder that others can open", %{env: env, dir: dir} do
      File.mkdir_p!(dir)
      File.chmod!(dir, 0o755)

      Keys.create_missing!(env)

      assert mode(dir) == 0o700
    end

    test "writes to ~/.config when XDG_CONFIG_HOME is not set, whatever LANTERNHALL_CONFIG says",
         %{tmp_dir: tmp_dir} do
      env = %{"HOME" => tmp_dir, "LANTERNHALL_CONFIG" => "/etc/lanternhall/config.exs"}

      assert [path | _] = Keys.create_missing!(env)
      assert path == Path.join(tmp_dir, ".config/lanternhall/keys/vault.key")
    end

    test "stops when no variable says where the folder is" do
      assert_raise RuntimeError, ~r/^lanternhall config: HOME must be set/, fn ->
        Keys.create_missing!(%{})
      end
    end
  end
end
