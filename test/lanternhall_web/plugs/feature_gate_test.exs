defmodule LanternhallWeb.Plugs.FeatureGateTest do
  use ExUnit.Case, async: true

  alias LanternhallWeb.Plugs.FeatureGate
  alias LanternhallWeb.RawHTTP

  @port LanternhallWeb.Endpoint.struct_url().port

  defp get(path, accept \\ "text/html") do
    RawHTTP.request("GET #{path} HTTP/1.1", [{"host", "localhost:#{@port}"}, {"accept", accept}])
  end

  defp get_with_reload_status(path) do
    RawHTTP.request("GET #{path} HTTP/1.1", [
      {"host", "localhost:#{@port}"},
      {"accept", "text/html"},
      {"cookie", "__phoenix_reload_status__=any"}
    ])
  end

  defp post(path) do
    RawHTTP.request("POST #{path} HTTP/1.1", [
      {"host", "localhost:#{@port}"},
      {"accept", "text/html"},
      {"content-length", "0"}
    ])
  end

  describe "a URL with no route" do
    test "answers 404 with the error page, its theme script under the reply's own nonce" do
      response = get("/no-such-page")
      page = LazyHTML.from_document(response.body)

      assert response.status == 404
      assert response.headers["content-type"] == ["text/html; charset=utf-8"]
      assert response.body =~ ~r/\A<!DOCTYPE html>/
      assert page |> LazyHTML.query("header h1") |> LazyHTML.text() == "Not Found"
      assert page |> LazyHTML.query("#error-status") |> LazyHTML.text() |> String.trim() == "404"

      assert [policy] = response.headers["content-security-policy"]
      assert [_, nonce] = Regex.run(~r/script-src 'self' 'nonce-([^']+)'/, policy)
      assert page |> LazyHTML.query("script") |> LazyHTML.attribute("nonce") == [nonce]
    end

    test "answers 404 with the status message as JSON to a client that asks for JSON" do
      response = get("/no-such-page", "application/json")

      assert response.status == 404
      assert response.headers["content-type"] == ["application/json; charset=utf-8"]
      assert JSON.decode!(response.body) == %{"errors" => %{"detail" => "Not Found"}}
    end
  end

  test "an enabled feature's plain route responds" do
    response = get("/fixtures/core/plain")

    assert response.status == 200
    assert response.body == "fixture_core plain route"
  end

  test "a disabled feature's plain route answers exactly like a URL with no route" do
    disabled = get("/fixtures/personal/plain")

    assert disabled.status == 404
    assert RawHTTP.shape(disabled) == RawHTTP.shape(get("/no-such-page"))
  end

  test "a disabled feature's plain route answers like a URL with no route for any request" do
    assert RawHTTP.shape(get("/fixtures/personal/plain", "application/json")) ==
             RawHTTP.shape(get("/no-such-page", "application/json"))

    assert RawHTTP.shape(get("/fixtures/personal/plain?_format=json")) ==
             RawHTTP.shape(get("/no-such-page?_format=json"))

    assert RawHTTP.shape(post("/fixtures/personal/plain")) == RawHTTP.shape(post("/no-such-page"))
  end

  test "a disabled feature's plain route expires a reload status cookie exactly like a URL with no route" do
    disabled = get_with_reload_status("/fixtures/personal/plain")
    missing = get_with_reload_status("/no-such-page")

    assert [expiry] = disabled.headers["set-cookie"]
    assert expiry =~ ~r/^__phoenix_reload_status__=;.*max-age=0/
    assert missing.headers["set-cookie"] == [expiry]
    assert RawHTTP.shape(disabled) == RawHTTP.shape(missing)
  end

  test "raises for an id no feature has, so a mistyped gate fails loudly" do
    conn = Plug.Test.conn(:get, "/")

    assert_raise ArgumentError, "no feature has id :fixture_typo", fn ->
      FeatureGate.call(conn, FeatureGate.init(:fixture_typo))
    end
  end
end
