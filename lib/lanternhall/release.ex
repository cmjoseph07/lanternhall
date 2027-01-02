defmodule Lanternhall.Release do
  @moduledoc false

  alias Lanternhall.Platform.Keys

  @spec setup_keys() :: :ok
  def setup_keys do
    env = System.get_env()

    for path <- Keys.create_missing!(env), do: IO.puts("created #{path}")
    _keys = Keys.load!(env)

    :ok
  end
end
