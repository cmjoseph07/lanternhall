defmodule LanternhallWeb.FeatureGateTest do
  use LanternhallWeb.ConnCase

  import Phoenix.LiveViewTest

  alias LanternhallWeb.{DisabledFeatureError, FeatureGate, RawHTTP}

  @port LanternhallWeb.Endpoint.struct_url().port

  defp raw_get(path, accept \\ "text/html") do
    RawHTTP.request("GET #{path} HTTP/1.1", [{"host", "localhost:#{@port}"}, {"accept", accept}])
  end

  defp raw_get_with_reload_status(path) do
    RawHTTP.request("GET #{path} HTTP/1.1", [
      {"host", "localhost:#{@port}"},
      {"accept", "text/html"},
      {"cookie", "__phoenix_reload_status__=any"}
    ])
  end

  test "an enabled feature's LiveView mounts", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/fixtures/core")

    assert has_element?(view, "#fixture-core")
  end

  test "a disabled feature's LiveView answers exactly like a URL with no route" do
    disabled = raw_get("/fixtures/personal")

    assert disabled.status == 404
    assert RawHTTP.shape(disabled) == RawHTTP.shape(raw_get("/no-such-page"))
  end

  test "a disabled feature's LiveView answers like a URL with no route for any format" do
    assert RawHTTP.shape(raw_get("/fixtures/personal", "application/json")) ==
             RawHTTP.shape(raw_get("/no-such-page", "application/json"))

    assert RawHTTP.shape(raw_get("/fixtures/personal?_format=json")) ==
             RawHTTP.shape(raw_get("/no-such-page?_format=json"))
  end

  test "a disabled feature's LiveView expires a reload status cookie exactly like a URL with no route" do
    disabled = raw_get_with_reload_status("/fixtures/personal")
    missing = raw_get_with_reload_status("/no-such-page")

    assert [expiry] = disabled.headers["set-cookie"]
    assert expiry =~ ~r/^__phoenix_reload_status__=;.*max-age=0/
    assert missing.headers["set-cookie"] == [expiry]
    assert RawHTTP.shape(disabled) == RawHTTP.shape(missing)
  end

  test "live navigation into a disabled feature's LiveView ends in the 404 reply", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/fixtures/core")

    redirect = view |> element("#to-fixture-personal") |> render_click()

    assert {:error, {:live_redirect, %{to: "/fixtures/personal"}}} = redirect

    assert {404, _headers, body} =
             assert_error_sent(404, fn -> follow_redirect(redirect, conn) end)

    page = LazyHTML.from_document(body)

    assert page |> LazyHTML.query("header h1") |> LazyHTML.text() == "Not Found"
    assert page |> LazyHTML.query("#fixture-personal") |> Enum.count() == 0
  end

  describe "on_mount/4" do
    test "continues for an enabled feature" do
      socket = %Phoenix.LiveView.Socket{}

      assert FeatureGate.on_mount(:fixture_core, %{}, %{}, socket) == {:cont, socket}
    end

    # A connected mount that raises an exception with a 4xx status makes the LiveView
    # client reload the page, whose HTTP render then raises again and answers 404. This
    # happens when an open window reconnects after a restart that disabled the feature.
    test "raises a 404 error for a disabled feature" do
      error =
        assert_raise DisabledFeatureError,
                     "feature :fixture_personal is disabled on this install",
                     fn ->
                       FeatureGate.on_mount(
                         :fixture_personal,
                         %{},
                         %{},
                         %Phoenix.LiveView.Socket{}
                       )
                     end

      assert Plug.Exception.status(error) == 404
    end
  end
end
