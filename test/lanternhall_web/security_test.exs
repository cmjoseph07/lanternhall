defmodule LanternhallWeb.SecurityTest do
  use ExUnit.Case, async: true

  @moduletag :capture_log

  alias LanternhallWeb.RawHTTP
  alias Phoenix.LiveView.Static

  @port LanternhallWeb.Endpoint.struct_url().port

  describe "LiveView socket connect" do
    test "from Origin http://localhost:#{@port} is accepted" do
      response =
        RawHTTP.websocket_upgrade([
          {"host", "localhost:#{@port}"},
          {"origin", "http://localhost:#{@port}"}
        ])

      assert response.status == 101
    end

    for origin <- ["http://evil.test", "http://127.0.0.1:#{@port}", "http://localhost:4000"] do
      test "from Origin #{origin} is refused" do
        response =
          RawHTTP.websocket_upgrade([{"host", "localhost:#{@port}"}, {"origin", unquote(origin)}])

        assert response.status == 403
      end
    end

    test "over long-poll is not offered" do
      response =
        RawHTTP.request("GET /live/longpoll?vsn=2.0.0 HTTP/1.1", [
          {"host", "localhost:#{@port}"},
          {"origin", "http://localhost:#{@port}"}
        ])

      assert response.status == 404
    end
  end

  describe "the session cookie" do
    setup do
      response =
        RawHTTP.request("GET /fixtures/core HTTP/1.1", [
          {"host", "localhost:#{@port}"},
          {"accept", "text/html"}
        ])

      assert response.status == 200
      assert [cookie] = response.headers["set-cookie"]
      {:ok, cookie: cookie}
    end

    test "is named for this env, so other envs on the machine leave it alone", %{cookie: cookie} do
      assert cookie =~ ~r/^_lanternhall_test=/
    end

    test "is HttpOnly", %{cookie: cookie} do
      assert cookie =~ ~r/; HttpOnly(;|$)/
    end

    # Strict would drop the cookie when a link on another site opens the app, which
    # starts a new session and breaks the CSRF token of every tab already open.
    test "is SameSite=Lax, not Strict", %{cookie: cookie} do
      assert cookie =~ ~r/; SameSite=Lax(;|$)/
    end
  end

  describe "a form POST through the :browser pipeline" do
    setup do
      page =
        RawHTTP.request("GET /fixtures/core HTTP/1.1", [
          {"host", "localhost:#{@port}"},
          {"accept", "text/html"}
        ])

      [set_cookie] = page.headers["set-cookie"]
      [cookie | _attributes] = String.split(set_cookie, ";")

      [token] =
        page.body
        |> LazyHTML.from_document()
        |> LazyHTML.query("meta[name=csrf-token]")
        |> LazyHTML.attribute("content")

      {:ok, cookie: cookie, token: token}
    end

    defp post_plain(headers, body, content_type \\ "application/x-www-form-urlencoded") do
      RawHTTP.request(
        "POST /fixtures/core/plain HTTP/1.1",
        [
          {"host", "localhost:#{@port}"},
          {"accept", "text/html"},
          {"content-type", content_type},
          {"content-length", Integer.to_string(byte_size(body))} | headers
        ],
        body
      )
    end

    test "with the page's token and session cookie is let through", ctx do
      body = URI.encode_query(%{"_csrf_token" => ctx.token})
      response = post_plain([{"cookie", ctx.cookie}], body)

      assert response.status == 200
      assert response.body == "fixture_core plain post"
    end

    test "without a token is refused with 403", %{cookie: cookie} do
      assert post_plain([{"cookie", cookie}], "").status == 403
    end

    test "with a token but no session cookie is refused with 403", %{token: token} do
      assert post_plain([], URI.encode_query(%{"_csrf_token" => token})).status == 403
    end

    test "as a multipart body is refused with 403, its token unread", ctx do
      body =
        "--b\r\ncontent-disposition: form-data; name=\"_csrf_token\"\r\n\r\n" <>
          ctx.token <> "\r\n--b--\r\n"

      response = post_plain([{"cookie", ctx.cookie}], body, "multipart/form-data; boundary=b")

      assert response.status == 403
    end
  end

  describe "the reload status cookie on a LiveView page" do
    defp page_with_reload_status(token) do
      RawHTTP.request("GET /fixtures/core HTTP/1.1", [
        {"host", "localhost:#{@port}"},
        {"accept", "text/html"},
        {"cookie", "__phoenix_reload_status__=#{token}"}
      ])
    end

    defp signed_reload_status(seconds_ago) do
      Static.sign_token(
        LanternhallWeb.Endpoint,
        %{status: 404, view: "LanternhallWeb.SomeLive", exception: nil, stack: []},
        signed_at: System.os_time(:second) - seconds_ago
      )
    end

    test "is ignored when it is another token that LiveView signed, as the session token of a page" do
      token = Static.sign_token(LanternhallWeb.Endpoint, %{id: "phx-fixture", session: %{}})

      assert page_with_reload_status(token).status == 200
    end

    test "is ignored and expired when LiveView did not sign it, as one set from another localhost port" do
      response = page_with_reload_status("x")

      assert response.status == 200

      assert Enum.any?(
               response.headers["set-cookie"],
               &(&1 =~ ~r/^__phoenix_reload_status__=;.*max-age=0/)
             )
    end

    test "is ignored once it is older than the 60 seconds that LiveView's client keeps it" do
      assert page_with_reload_status(signed_reload_status(61)).status == 200
    end

    test "gives the page its status while it is younger than those 60 seconds" do
      assert page_with_reload_status(signed_reload_status(55)).status == 404
    end
  end
end
