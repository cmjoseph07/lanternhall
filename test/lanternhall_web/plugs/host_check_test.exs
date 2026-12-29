defmodule LanternhallWeb.Plugs.HostCheckTest do
  use ExUnit.Case, async: true

  # Bandit logs every request it rejects itself (no Host on HTTP/1.1).
  @moduletag :capture_log

  alias LanternhallWeb.RawHTTP

  @port LanternhallWeb.Endpoint.struct_url().port

  @bad_hosts [
    {"127.0.0.1:#{@port}", "the loopback address instead of localhost"},
    {"evil.test", "a foreign name, as in DNS rebinding"},
    {"evil.test:#{@port}", "a foreign name with the app's port"},
    {"localhost:4000", "the wrong port"},
    {"localhost", "no port"}
  ]

  describe "a plain request" do
    test "with Host localhost:#{@port} passes" do
      response = RawHTTP.request("GET /healthz HTTP/1.1", [{"host", "localhost:#{@port}"}])

      assert response.status == 200
    end

    for {host, why} <- @bad_hosts do
      test "with Host #{host} (#{why}) gets 400 with a plain body" do
        response = RawHTTP.request("GET / HTTP/1.1", [{"host", unquote(host)}])

        assert response.status == 400
        assert response.headers["content-type"] == ["text/plain; charset=utf-8"]
        assert response.body == "Bad Request: open this app at http://localhost:#{@port}\n"
      end
    end

    test "without a Host header (HTTP/1.0) gets 400 with a plain body" do
      response = RawHTTP.request("GET / HTTP/1.0", [])

      assert response.status == 400
      assert response.headers["content-type"] == ["text/plain; charset=utf-8"]
      assert response.body == "Bad Request: open this app at http://localhost:#{@port}\n"
    end

    # HTTP/1.1 requires Host, so Bandit refuses the request before the app sees it.
    test "without a Host header (HTTP/1.1) gets 400 with an empty body" do
      response = RawHTTP.request("GET / HTTP/1.1", [])

      assert response.status == 400
      assert response.body == ""
    end

    for {path, kind} <- [
          {"/healthz", "the health check"},
          {"/manifest.webmanifest", "a static file"},
          {"/images/logo.svg", "a static file in a directory"},
          {"/no-such-page", "a path with no route"},
          {"/fixtures/core/plain", "a feature's route"}
        ] do
      test "for #{path} (#{kind}) with a bad Host gets 400 with a plain body" do
        response = RawHTTP.request("GET #{unquote(path)} HTTP/1.1", [{"host", "evil.test"}])

        assert response.status == 400
        assert response.headers["content-type"] == ["text/plain; charset=utf-8"]
        assert response.body == "Bad Request: open this app at http://localhost:#{@port}\n"
      end
    end

    test "with a bad Host stops at the check" do
      conn =
        Phoenix.ConnTest.dispatch(
          %{Phoenix.ConnTest.build_conn() | host: "evil.test"},
          LanternhallWeb.Endpoint,
          :get,
          "/"
        )

      assert conn.halted
      assert conn.status == 400
    end

    test "rejected with a bad Host still carries the security headers" do
      response = RawHTTP.request("GET / HTTP/1.1", [{"host", "evil.test"}])

      assert response.status == 400
      assert response.headers["x-content-type-options"] == ["nosniff"]
      assert [csp] = response.headers["content-security-policy"]
      assert csp =~ "default-src 'none'"
    end
  end

  describe "a LiveView WebSocket upgrade" do
    test "with Host localhost:#{@port} is accepted" do
      response =
        RawHTTP.websocket_upgrade([
          {"host", "localhost:#{@port}"},
          {"origin", "http://localhost:#{@port}"}
        ])

      assert response.status == 101
    end

    for {host, why} <- @bad_hosts do
      test "with Host #{host} (#{why}) gets 400 with a plain body" do
        response =
          RawHTTP.websocket_upgrade([
            {"host", unquote(host)},
            {"origin", "http://localhost:#{@port}"}
          ])

        assert response.status == 400
        assert response.body == "Bad Request: open this app at http://localhost:#{@port}\n"
      end
    end

    test "without a Host header gets 400 with an empty body" do
      response = RawHTTP.websocket_upgrade([{"origin", "http://localhost:#{@port}"}])

      assert response.status == 400
      assert response.body == ""
    end
  end
end
