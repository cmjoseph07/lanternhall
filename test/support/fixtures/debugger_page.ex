defmodule Lanternhall.Fixtures.DebuggerPage do
  @moduledoc false
  use Plug.Builder
  use Plug.Debugger

  alias LanternhallWeb.Plugs.SecurityHeaders
  alias Plug.Conn.WrapperError

  plug SecurityHeaders, dev_tools: true
  plug :crash

  defp crash(conn, _opts),
    do: WrapperError.reraise(conn, :error, RuntimeError.exception("crash"), [])
end
