defmodule LanternhallWeb.LogTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import LanternhallWeb.ConnCase, only: [put_log_level: 2]

  alias LanternhallWeb.RawHTTP

  @port LanternhallWeb.Endpoint.struct_url().port

  test "of a page that connects shows its parameters without the CSRF token", context do
    put_log_level(context, :info)

    log =
      capture_log(fn ->
        RawHTTP.websocket_upgrade(
          [{"host", "localhost:#{@port}"}, {"origin", "http://localhost:#{@port}"}],
          %{"_csrf_token" => "t0ken-of-the-page"}
        )
      end)

    assert log =~ ~s("_csrf_token" => "[FILTERED]")
    refute log =~ "t0ken-of-the-page"
  end

  test "hides every parameter that Phoenix hides by default" do
    {:ok, [{:application, :phoenix, phoenix}]} =
      :file.consult(Application.app_dir(:phoenix, "ebin/phoenix.app"))

    assert [_ | _] = names = phoenix[:env][:filter_parameters]

    refute names |> Map.new(&{&1, "shown"}) |> Phoenix.Logger.filter_values() |> inspect() =~
             "shown"
  end
end
