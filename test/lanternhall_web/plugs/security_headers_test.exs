defmodule LanternhallWeb.Plugs.SecurityHeadersTest do
  use LanternhallWeb.ConnCase

  alias Lanternhall.Fixtures.DebuggerPage
  alias LanternhallWeb.Plugs.SecurityHeaders
  alias LanternhallWeb.RawHTTP

  @port LanternhallWeb.Endpoint.struct_url().port

  @csp ~r/\Adefault-src 'none'; script-src 'self' 'nonce-(?<nonce>[A-Za-z0-9+\/]{22}==)'; style-src 'self'; img-src 'self' data:; font-src 'self'; connect-src 'self'; manifest-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'\z/

  @other_headers %{
    "x-content-type-options" => "nosniff",
    "referrer-policy" => "no-referrer",
    "cross-origin-resource-policy" => "same-origin",
    "permissions-policy" => "camera=(), microphone=(), geolocation=()"
  }

  describe "HTML response" do
    test "carries the exact headers and a nonce matching the inline theme script", %{conn: conn} do
      conn = get(conn, ~p"/")

      assert html_response(conn, 200)
      nonce = assert_security_headers(conn)
      assert get_resp_header(conn, "cache-control") == ["no-store"]

      scripts =
        conn.resp_body
        |> LazyHTML.from_document()
        |> LazyHTML.query("script:not([src])")

      assert Enum.count(scripts) == 1
      assert LazyHTML.attribute(scripts, "nonce") == [nonce]
    end

    test "gets a fresh nonce on every request", %{conn: conn} do
      first = conn |> get(~p"/") |> assert_security_headers()
      second = build_conn() |> get(~p"/") |> assert_security_headers()

      refute first == second
    end
  end

  describe "static response" do
    test "a digested request is cached for a year, immutable", %{conn: conn} do
      conn = get(conn, "/manifest.webmanifest?vsn=d")

      assert response(conn, 200)
      assert_security_headers(conn)
      assert get_resp_header(conn, "cache-control") == ["public, max-age=31536000, immutable"]
    end

    test "a non-digested request is revalidated by etag", %{conn: conn} do
      conn = get(conn, "/manifest.webmanifest")

      assert response(conn, 200)
      assert_security_headers(conn)
      assert get_resp_header(conn, "cache-control") == ["public"]
      assert [_etag] = get_resp_header(conn, "etag")
    end
  end

  describe "/healthz response" do
    test "carries the exact headers and is never stored", %{conn: conn} do
      conn = get(conn, ~p"/healthz")

      assert json_response(conn, 200)
      assert_security_headers(conn)
      assert get_resp_header(conn, "cache-control") == ["no-store"]
    end
  end

  describe "error response" do
    test "keeps the strict policy outside dev", %{conn: conn} do
      conn = conn |> SecurityHeaders.call(SecurityHeaders.init([])) |> send_resp(500, "")

      assert_security_headers(conn)
    end

    for {why, request_line, headers, body, status} <- [
          {"a JSON body that does not parse", "POST /healthz HTTP/1.1",
           [{"content-type", "application/json"}, {"content-length", "1"}], "{", 400},
          {"a query string that is not UTF-8", "GET /?a=%ff HTTP/1.1", [], "", 400},
          {"a static path that climbs out of its directory", "GET /images/..%2fx HTTP/1.1", [],
           "", 400},
          {"a page that exits", "GET /fixtures/core?exit HTTP/1.1", [], "", 500}
        ] do
      @tag :capture_log
      test "#{why} gets #{status} with the exact headers" do
        response =
          RawHTTP.request(
            unquote(request_line),
            [{"host", "localhost:#{@port}"}, {"connection", "close"} | unquote(headers)],
            unquote(body)
          )

        assert response.status == unquote(status)
        assert [csp] = response.headers["content-security-policy"]
        assert csp =~ @csp

        for {name, value} <- @other_headers do
          assert response.headers[name] == [value], name
        end

        assert response.headers["cache-control"] == ["no-store"]
        refute response.headers["cross-origin-opener-policy"]
        refute response.headers["cross-origin-embedder-policy"]
      end
    end
  end

  describe "dev tools carve-out (dev only, SPEC-platform.md section 3.3)" do
    setup do
      %{opts: SecurityHeaders.init(dev_tools: true)}
    end

    for status <- [200, 302, 399] do
      test "a #{status} page also allows the live-reload frame", %{conn: conn, opts: opts} do
        conn = conn |> SecurityHeaders.call(opts) |> send_resp(unquote(status), "")

        [csp] = get_resp_header(conn, "content-security-policy")
        assert csp =~ ~r/; frame-ancestors 'none'; frame-src 'self'\z/
        assert String.replace(csp, "; frame-src 'self'", "") =~ @csp
      end
    end

    for {path, ancestors} <- [
          {"/phoenix/live_reload/frame", "'self'"},
          {"/dev/dashboard/home", "'none'"}
        ],
        status <- [200, 500] do
      test "#{path} with #{status} keeps only frame-ancestors #{ancestors}", %{opts: opts} do
        conn =
          :get
          |> build_conn(unquote(path))
          |> SecurityHeaders.call(opts)
          |> send_resp(unquote(status), "")

        assert get_resp_header(conn, "content-security-policy") ==
                 ["frame-ancestors #{unquote(ancestors)}"]

        assert_other_headers(conn)
      end
    end

    for status <- [400, 404, 500] do
      test "a #{status} error page keeps only frame-ancestors 'none' for the debugger",
           %{conn: conn, opts: opts} do
        conn = conn |> SecurityHeaders.call(opts) |> send_resp(unquote(status), "")

        assert get_resp_header(conn, "content-security-policy") == ["frame-ancestors 'none'"]
        assert_other_headers(conn)
      end
    end

    for path <- ["/", "/dev/dashboard/home"] do
      test "the debugger's own page at #{path} keeps frame-ancestors 'none'" do
        conn = :get |> build_conn(unquote(path)) |> put_req_header("accept", "text/html")

        {500, headers, _page} = assert_error_sent(500, fn -> DebuggerPage.call(conn, []) end)

        assert {"content-security-policy", "frame-ancestors 'none'"} in headers
      end
    end
  end

  defp assert_security_headers(conn) do
    assert [csp] = get_resp_header(conn, "content-security-policy")
    assert %{"nonce" => nonce} = Regex.named_captures(@csp, csp)
    assert conn.assigns.csp_nonce == nonce
    assert_other_headers(conn)
    assert get_resp_header(conn, "cross-origin-opener-policy") == []
    assert get_resp_header(conn, "cross-origin-embedder-policy") == []
    nonce
  end

  defp assert_other_headers(conn) do
    for {name, value} <- @other_headers do
      assert get_resp_header(conn, name) == [value], "#{name}"
    end
  end
end
