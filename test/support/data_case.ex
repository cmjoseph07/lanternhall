defmodule Lanternhall.DataCase do
  @moduledoc false

  use ExUnit.CaseTemplate

  alias Ecto.Adapters.SQL.Sandbox

  using opts do
    if opts[:async] do
      raise ArgumentError,
            "#{inspect(__MODULE__)} cannot be async: SQLite allows one write transaction at a time"
    end

    quote do
      alias Lanternhall.Repo
    end
  end

  setup do
    pid = Sandbox.start_owner!(Lanternhall.Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(pid) end)
  end
end
