defmodule Lanternhall.Platform.Keys do
  @moduledoc false

  import Bitwise

  alias Lanternhall.Platform.Config

  Module.register_attribute(__MODULE__, :sobelow_skip, persist: true)

  @files [vault: "vault.key", secret_key_base: "secret_key_base", cookie: "cookie"]
  @dir_mode 0o700
  @file_mode 0o600
  @key_bytes 32

  @type t :: %{vault: <<_::256>>, secret_key_base: <<_::512>>, cookie: <<_::512>>}

  @spec load!(Config.env()) :: t()
  def load!(env) do
    dir = dir!(env)
    keys = for {key, file} <- @files, do: {key, read(Path.join(dir, file))}

    case dir_errors(dir) ++ for({_key, {:error, error}} <- keys, do: error) do
      [] ->
        keys
        |> Map.new(fn {key, {:ok, digits}} -> {key, digits} end)
        |> Map.update!(:vault, &Base.decode16!(&1, case: :mixed))

      errors ->
        raise Config.format_errors(errors)
    end
  end

  @sobelow_skip ["Traversal.FileModule"]
  @spec create_missing!(Config.env()) :: [Path.t()]
  def create_missing!(env) do
    dir = dir!(env)
    File.mkdir_p!(dir)
    File.chmod!(dir, @dir_mode)

    for {_key, file} <- @files,
        path = Path.join(dir, file),
        not File.exists?(path),
        created?(path),
        do: path
  end

  defp dir!(env) do
    case Config.dir(env) do
      {:ok, dir} -> Path.join(dir, "keys")
      {:error, errors} -> raise Config.format_errors(errors)
    end
  end

  @sobelow_skip ["Traversal.FileModule"]
  defp created?(path) do
    draft = path <> "." <> Base.encode16(:crypto.strong_rand_bytes(8))
    File.write!(draft, [new_digits(), "\n"], [:sync])
    File.chmod!(draft, @file_mode)
    linked = File.ln(draft, path)
    File.rm!(draft)

    case linked do
      :ok -> true
      {:error, :eexist} -> false
    end
  end

  defp new_digits, do: @key_bytes |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower)

  @sobelow_skip ["Traversal.FileModule"]
  defp read(path) do
    with {:ok, %File.Stat{mode: mode}} <- File.stat(path),
         :ok <- check_mode(mode, @file_mode),
         {:ok, content} <- File.read(path),
         {:ok, digits} <- check_digits(content) do
      {:ok, digits}
    else
      {:error, reason} -> {:error, {path, describe(reason)}}
    end
  end

  defp dir_errors(dir) do
    with {:ok, %File.Stat{mode: mode}} <- File.stat(dir),
         {:error, reason} <- check_mode(mode, @dir_mode) do
      [{dir, reason}]
    else
      _closed_or_missing -> []
    end
  end

  defp check_mode(mode, allowed) do
    case mode &&& 0o777 do
      mode when (mode &&& bnot(allowed)) == 0 ->
        :ok

      mode ->
        {:error, "must have mode #{octal(allowed)} or stricter, got #{octal(mode)}"}
    end
  end

  defp octal(mode), do: mode |> Integer.to_string(8) |> String.pad_leading(4, "0")

  defp check_digits(content) do
    case Regex.run(~r/\A([0-9a-fA-F]{64})\n?\z/, content) do
      [_content, digits] -> {:ok, digits}
      nil -> {:error, "must hold 64 hexadecimal digits and nothing else"}
    end
  end

  defp describe(:enoent),
    do: "does not exist; run bin/lanternhall eval 'Lanternhall.Release.setup_keys()'"

  defp describe(reason) when is_atom(reason),
    do: "could not be read: #{:file.format_error(reason)}"

  defp describe(reason), do: reason
end
