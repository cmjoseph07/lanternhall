defmodule Lanternhall.Platform.HTTPTest do
  use Lanternhall.DataCase

  import ExUnit.CaptureLog

  alias Lanternhall.Platform.CallLog.Entry
  alias Lanternhall.Platform.HTTP
  alias Lanternhall.Platform.HTTP.DisallowedHost

  require Logger

  setup {Req.Test, :verify_on_exit!}

  defp answer(status, body) do
    Req.Test.expect(HTTP, &Plug.Conn.send_resp(&1, status, body))
  end

  defp rows, do: Entry |> Repo.all() |> Enum.sort_by(& &1.id)

  describe "request/2 to a host on the allowlist" do
    test "sends one request and returns the response" do
      Req.Test.expect(HTTP, &Req.Test.json(&1, %{items: 2}))

      assert {:ok, %Req.Response{status: 200, body: %{"items" => 2}}} =
               HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items")
    end

    test "writes one row with the call" do
      answer(201, "12345")

      {:ok, _response} =
        HTTP.request(:fixture_core,
          method: :post,
          url: "https://api.fixture-core.test/items",
          body: "abc"
        )

      assert [
               %Entry{
                 feature: "fixture_core",
                 method: "POST",
                 host: "api.fixture-core.test",
                 path: "/items",
                 status: 201,
                 outcome: :ok,
                 request_bytes: 3,
                 response_bytes: 5,
                 origin: nil
               } = row
             ] = rows()

      assert row.duration_ms >= 0
      assert DateTime.diff(DateTime.utc_now(), row.inserted_at) in 0..5
    end

    test "counts the bytes of a JSON body as they are sent" do
      answer(200, "")

      {:ok, _response} =
        HTTP.request(:fixture_core,
          method: :put,
          url: "https://api.fixture-core.test/items/1",
          json: %{a: 1}
        )

      assert [%Entry{request_bytes: 7, response_bytes: 0}] = rows()
    end

    test "logs a status of 400 or more as an http_error" do
      answer(503, "busy")

      assert {:ok, %Req.Response{status: 503}} =
               HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items")

      assert [%Entry{status: 503, outcome: :http_error}] = rows()
    end

    test "logs a transport error with no status" do
      Req.Test.expect(HTTP, &Req.Test.transport_error(&1, :econnrefused))

      assert {:error, %Req.TransportError{reason: :econnrefused}} =
               HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items")

      assert [%Entry{status: nil, outcome: :transport_error, response_bytes: 0}] = rows()
    end

    test "takes the origin from the metadata of the calling process" do
      answer(200, "")
      Logger.metadata(origin: "oban:42")

      {:ok, _response} = HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items")

      assert [%Entry{origin: "oban:42"}] = rows()
    end

    test "takes a port that a feature names, plain http to localhost, and a host in capitals" do
      Req.Test.expect(HTTP, 3, &Plug.Conn.send_resp(&1, 200, ""))

      for url <- [
            "https://api.fixture-core.test:8443/",
            "http://localhost:4010/",
            "https://API.Fixture-Core.test/"
          ] do
        assert {:ok, %Req.Response{status: 200}} = HTTP.request(:fixture_core, url: url)
      end

      assert Enum.map(rows(), &{&1.host, &1.path}) == [
               {"api.fixture-core.test:8443", "/"},
               {"localhost:4010", "/"},
               {"api.fixture-core.test", "/"}
             ]
    end

    test "returns a redirect and follows none" do
      Req.Test.expect(HTTP, fn conn ->
        conn
        |> Plug.Conn.put_resp_header("location", "https://api.fixture-core.test/next")
        |> Plug.Conn.send_resp(302, "")
      end)

      assert {:ok, %Req.Response{status: 302}} =
               HTTP.request(:fixture_core,
                 url: "https://api.fixture-core.test/items",
                 redirect: true
               )

      assert [%Entry{status: 302, outcome: :ok, path: "/items"}] = rows()
    end

    test "writes one row for each try of a call that is retried" do
      Req.Test.expect(HTTP, 2, &Plug.Conn.send_resp(&1, 503, ""))

      assert {:ok, %Req.Response{status: 503}} =
               HTTP.request(:fixture_core,
                 url: "https://api.fixture-core.test/items",
                 retry: :transient,
                 max_retries: 1,
                 retry_delay: 0,
                 retry_log_level: false
               )

      assert [%Entry{status: 503}, %Entry{status: 503}] = rows()
    end

    test "writes one row for a response whose body cannot be decoded" do
      Req.Test.expect(HTTP, fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(200, "{")
      end)

      assert {:error, _exception} =
               HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items")

      assert [%Entry{status: 200, outcome: :ok}] = rows()
    end
  end

  describe "request/2 to a host outside the allowlist" do
    test "sends nothing, returns the host and writes one blocked row" do
      assert {:error, %DisallowedHost{host: "api.elsewhere.test"} = error} =
               HTTP.request(:fixture_core, url: "https://api.elsewhere.test/items?page=2")

      assert Exception.message(error) == "api.elsewhere.test is not on the outbound allowlist"

      assert [
               %Entry{
                 feature: "fixture_core",
                 method: "GET",
                 host: "api.elsewhere.test",
                 path: "/items",
                 status: nil,
                 outcome: :blocked,
                 duration_ms: 0,
                 request_bytes: 0,
                 response_bytes: 0
               }
             ] = rows()
    end

    test "refuses the host of a feature the install leaves disabled" do
      assert {:error, %DisallowedHost{host: "api.fixture-integration.test"}} =
               HTTP.request(:fixture_integration, url: "https://api.fixture-integration.test/")

      assert [%Entry{outcome: :blocked}] = rows()
    end

    test "refuses another port, a subdomain and plain http of an allowed host" do
      for {url, host} <- [
            {"https://api.fixture-core.test:9443/", "api.fixture-core.test:9443"},
            {"https://sub.api.fixture-core.test/", "sub.api.fixture-core.test"},
            {"http://api.fixture-core.test/", "api.fixture-core.test:80"},
            {"http://api.fixture-core.test:8443/", "api.fixture-core.test:8443"},
            {"http://api.fixture-core.test:443/", "api.fixture-core.test"},
            {"https://localhost/", "localhost"}
          ] do
        assert {:error, %DisallowedHost{host: ^host}} = HTTP.request(:fixture_core, url: url)
      end

      assert Enum.map(rows(), & &1.outcome) == List.duplicate(:blocked, 6)
    end

    test "does not try a blocked call again" do
      assert {:error, %DisallowedHost{}} =
               HTTP.request(:fixture_core,
                 url: "https://api.elsewhere.test/",
                 retry: fn _request, _error -> true end,
                 retry_delay: 0,
                 retry_log_level: false
               )

      assert [%Entry{outcome: :blocked}] = rows()
    end
  end

  describe "request/2 and secrets" do
    test "logs no query string" do
      answer(200, "")

      log =
        capture_log(fn ->
          {:ok, _response} =
            HTTP.request(:fixture_core,
              url: "https://api.fixture-core.test/items?token=s3cret-in-url",
              params: [key: "s3cret-in-params"]
            )
        end)

      assert [%Entry{path: "/items"} = row] = rows()
      refute inspect(row) =~ "s3cret"
      refute log =~ "s3cret"
    end

    test "logs [redacted] for a path that the caller marks sensitive" do
      answer(200, "")

      log =
        capture_log(fn ->
          {:ok, _response} =
            HTTP.request(:fixture_core,
              url: "https://api.fixture-core.test/calendar/s3cret-in-path.ics",
              sensitive_path: true
            )

          {:error, _error} =
            HTTP.request(:fixture_core,
              url: "https://api.elsewhere.test/calendar/s3cret-in-path.ics",
              sensitive_path: true
            )
        end)

      assert [%Entry{path: "[redacted]"}, %Entry{path: "[redacted]", outcome: :blocked}] = rows()
      refute inspect(rows()) =~ "s3cret"
      refute log =~ "s3cret"
    end

    test "sends Authorization, Cookie and a marked header, and shows none of them" do
      test = self()

      Req.Test.expect(HTTP, fn conn ->
        send(test, {:received, conn.req_headers})
        Plug.Conn.send_resp(conn, 200, "")
      end)

      log =
        capture_log(fn ->
          {:ok, response} =
            HTTP.request(:fixture_core,
              url: "https://api.fixture-core.test/items",
              headers: [
                authorization: "s3cret-authorization",
                cookie: "session=s3cret-cookie",
                x_api_key: "s3cret-marked",
                accept: "text/plain"
              ],
              sensitive_headers: ["X-Api-Key"],
              retry: fn request, _response ->
                send(test, {:seen, inspect(request)})
                false
              end
            )

          Logger.warning(inspect(response))
        end)

      assert_received {:received, received}
      assert {"authorization", "s3cret-authorization"} in received
      assert {"cookie", "session=s3cret-cookie"} in received
      assert {"x-api-key", "s3cret-marked"} in received

      assert_received {:seen, seen}
      assert seen =~ "text/plain"
      refute seen =~ "s3cret"
      refute log =~ "s3cret"
      refute inspect(rows()) =~ "s3cret"
    end

    test "sends the hidden headers again when a call is retried" do
      test = self()

      Req.Test.expect(HTTP, 2, fn conn ->
        send(test, {:received, Plug.Conn.get_req_header(conn, "cookie")})
        Plug.Conn.send_resp(conn, 503, "")
      end)

      {:ok, _response} =
        HTTP.request(:fixture_core,
          url: "https://api.fixture-core.test/items",
          headers: [cookie: "session=s3cret-cookie"],
          retry: :transient,
          max_retries: 1,
          retry_delay: 0,
          retry_log_level: false
        )

      assert_received {:received, ["session=s3cret-cookie"]}
      assert_received {:received, ["session=s3cret-cookie"]}
    end

    test "shows no token of the auth option" do
      test = self()

      Req.Test.expect(HTTP, fn conn ->
        send(test, {:received, Plug.Conn.get_req_header(conn, "authorization")})
        Plug.Conn.send_resp(conn, 200, "")
      end)

      {:ok, _response} =
        HTTP.request(:fixture_core,
          url: "https://api.fixture-core.test/items",
          auth: {:bearer, "s3cret-bearer"},
          retry: fn request, _response ->
            send(test, {:seen, inspect(request)})
            false
          end
        )

      assert_received {:received, ["Bearer s3cret-bearer"]}
      assert_received {:seen, seen}
      refute seen =~ "s3cret"
    end
  end
end
