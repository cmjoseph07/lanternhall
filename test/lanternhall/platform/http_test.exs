defmodule Lanternhall.Platform.HTTPTest do
  use Lanternhall.DataCase

  import ExUnit.CaptureLog
  import LanternhallWeb.ConnCase, only: [put_install: 2]

  alias Lanternhall.Fixtures.Features.{Core, Integration}
  alias Lanternhall.Platform.CallLog.Entry
  alias Lanternhall.Platform.HTTP
  alias Lanternhall.Platform.HTTP.DisallowedHost
  alias Lanternhall.Platform.PlatformFeature
  alias Lanternhall.SurplusAnswerAdapter

  require Logger

  setup {Req.Test, :verify_on_exit!}

  defp answer(status, body) do
    test = self()

    Req.Test.expect(HTTP, fn conn ->
      send(test, {:received, conn.req_headers})
      Plug.Conn.send_resp(conn, status, body)
    end)
  end

  defp rows, do: Entry |> Repo.all() |> Enum.sort_by(& &1.id)

  defp configure(options) do
    configured = Application.get_env(:lanternhall, HTTP)
    on_exit(fn -> Application.put_env(:lanternhall, HTTP, configured) end)
    Application.put_env(:lanternhall, HTTP, Keyword.merge(configured, options))
  end

  defp show_request_after_its_try do
    test = self()

    configure(
      retry: fn request, _result ->
        send(test, {:seen, inspect(request)})
        false
      end
    )
  end

  describe "request/2 to a host on the allowlist" do
    test "sends one request and returns the response" do
      Req.Test.expect(HTTP, &Req.Test.json(&1, %{items: 2}))

      assert {:ok, %Req.Response{status: 200, body: %{"items" => 2}}} =
               HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items")
    end

    test "calls a real server with no configuration, as in production, by any method" do
      configure([])
      Application.delete_env(:lanternhall, HTTP)
      url = LanternhallWeb.Endpoint.url() <> "/healthz"

      for options <- [[], [method: "get"]] do
        assert {:ok, %Req.Response{status: 200, body: %{"status" => "ok"}}} =
                 HTTP.request(:fixture_core, [url: url] ++ options)
      end

      assert {:ok, %Req.Response{status: 404}} =
               HTTP.request(:fixture_core, url: url, method: :propfind)

      assert [
               %Entry{method: "GET", path: "/healthz", status: 200, outcome: :ok},
               %Entry{method: "GET", status: 200},
               %Entry{method: "PROPFIND", status: 404}
             ] = rows()
    end

    test "writes one row with the call" do
      Req.Test.expect(HTTP, fn conn ->
        assert {:ok, "abc", conn} = Plug.Conn.read_body(conn)
        Plug.Conn.send_resp(conn, 201, "12345")
      end)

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

      assert DateTime.diff(DateTime.utc_now(), row.inserted_at) in 0..5
    end

    test "counts the bytes of a body as they are sent, and not its characters" do
      answer(200, "é")

      {:ok, _response} =
        HTTP.request(:fixture_core,
          method: :put,
          url: "https://api.fixture-core.test/items/1",
          json: %{a: "é"}
        )

      assert [%Entry{request_bytes: 10, response_bytes: 2}] = rows()
    end

    test "logs a status of 400 or more as an http_error, and a lower one as ok" do
      for status <- [399, 400, 503] do
        answer(status, "")

        assert {:ok, %Req.Response{status: ^status}} =
                 HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items")
      end

      assert Enum.map(rows(), &{&1.status, &1.outcome}) == [
               {399, :ok},
               {400, :http_error},
               {503, :http_error}
             ]
    end

    test "takes the host from base_url" do
      answer(200, "")

      assert {:ok, %Req.Response{status: 200}} =
               HTTP.request(:fixture_core,
                 base_url: "https://api.fixture-core.test",
                 url: "/items"
               )

      assert [%Entry{host: "api.fixture-core.test", path: "/items", outcome: :ok}] = rows()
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
      assert capture_log(fn -> Logger.warning("polled") end) =~ "origin=oban:42"
    end

    test "takes a port that a feature names, plain http to localhost, a host in capitals, and no path" do
      Req.Test.expect(HTTP, 4, &Plug.Conn.send_resp(&1, 200, ""))

      for url <- [
            "https://api.fixture-core.test:8443/",
            "http://localhost:4010/",
            "https://API.Fixture-Core.test/",
            "https://api.fixture-core.test"
          ] do
        assert {:ok, %Req.Response{status: 200}} = HTTP.request(:fixture_core, url: url)
      end

      assert Enum.map(rows(), &{&1.host, &1.path}) == [
               {"api.fixture-core.test:8443", "/"},
               {"localhost:4010", "/"},
               {"api.fixture-core.test", "/"},
               {"api.fixture-core.test", "/"}
             ]
    end

    test "takes a host of every enabled feature, whichever feature calls", context do
      put_install(context, features: [PlatformFeature, Core, Integration])
      Req.Test.expect(HTTP, 2, &Plug.Conn.send_resp(&1, 200, ""))

      for host <- ["api.fixture-core.test", "api.fixture-integration.test"] do
        assert {:ok, %Req.Response{status: 200}} =
                 HTTP.request(:fixture_core, url: "https://#{host}/")
      end
    end

    test "returns a redirect and follows none" do
      Req.Test.expect(HTTP, fn conn ->
        conn
        |> Plug.Conn.put_resp_header("location", "https://api.fixture-core.test:8443/next")
        |> Plug.Conn.send_resp(302, "")
      end)

      assert {:ok, %Req.Response{status: 302}} =
               HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items")

      assert [%Entry{status: 302, host: "api.fixture-core.test", path: "/items"}] = rows()
    end

    test "tries a call once, and hands a 429 with its Retry-After to the caller" do
      Req.Test.expect(HTTP, fn conn ->
        conn
        |> Plug.Conn.put_resp_header("retry-after", "1")
        |> Plug.Conn.send_resp(429, "")
      end)

      assert {:ok, %Req.Response{status: 429} = response} =
               HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items")

      assert Req.Response.get_header(response, "retry-after") == ["1"]
      assert [%Entry{status: 429, outcome: :http_error}] = rows()
    end

    test "writes one row for each request of a call that answers a digest challenge, each with its own time" do
      test = self()

      Req.Test.expect(HTTP, 2, fn conn ->
        authorization = Plug.Conn.get_req_header(conn, "authorization")
        send(test, {:received, authorization, Plug.Conn.get_req_header(conn, "cookie")})

        receive do
        after
          20 ->
            conn
            |> Plug.Conn.put_resp_header("www-authenticate", ~s|Digest realm="r", nonce="n"|)
            |> Plug.Conn.send_resp(if(authorization == [], do: 401, else: 200), "")
        end
      end)

      started_at = System.monotonic_time(:millisecond)

      assert {:ok, %Req.Response{status: 200}} =
               HTTP.request(:fixture_core,
                 url: "https://api.fixture-core.test/items",
                 auth: {:digest, "user:password"},
                 headers: [cookie: "session=1"]
               )

      elapsed = System.monotonic_time(:millisecond) - started_at

      assert_received {:received, [], ["session=1"]}
      assert_received {:received, ["Digest " <> _answer], ["session=1"]}

      assert [
               %Entry{status: 401, outcome: :http_error, duration_ms: first},
               %Entry{status: 200, outcome: :ok, duration_ms: second}
             ] = rows()

      assert first >= 20
      assert second >= 20
      assert first + second <= elapsed
    end

    test "writes one row for a response whose JSON is cut short, and returns no part of it" do
      Req.Test.expect(HTTP, fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(200, ~s|{"access_token": "s3cret-in-answer|)
      end)

      assert {:error, error} =
               HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items")

      assert Exception.message(error) == "decoding response body failed at byte 34"
      refute inspect(error) =~ "s3cret"
      assert [%Entry{status: 200, outcome: :ok}] = rows()
    end
  end

  describe "request/2 to a host outside the allowlist" do
    test "sends nothing, returns the host and writes one blocked row" do
      Logger.metadata(origin: "oban:42")

      assert {:error, %DisallowedHost{host: "api.elsewhere.test"} = error} =
               HTTP.request(:fixture_core,
                 method: :post,
                 url: "https://api.elsewhere.test/items?page=2",
                 body: "abc"
               )

      assert Exception.message(error) == "api.elsewhere.test is not on the outbound allowlist"

      assert [
               %Entry{
                 feature: "fixture_core",
                 method: "POST",
                 host: "api.elsewhere.test",
                 path: "/items",
                 status: nil,
                 outcome: :blocked,
                 duration_ms: 0,
                 request_bytes: 0,
                 response_bytes: 0,
                 origin: "oban:42"
               }
             ] = rows()
    end

    test "refuses the host of a feature the install leaves disabled" do
      assert {:error, %DisallowedHost{host: "api.fixture-integration.test"}} =
               HTTP.request(:fixture_integration, url: "https://api.fixture-integration.test/")

      assert [%Entry{outcome: :blocked}] = rows()
    end

    test "refuses another port, a subdomain and another scheme of an allowed host, and no host" do
      for {url, host} <- [
            {"https://api.fixture-core.test:9443/", "api.fixture-core.test:9443"},
            {"https://sub.api.fixture-core.test/", "sub.api.fixture-core.test"},
            {"http://api.fixture-core.test/", "api.fixture-core.test:80"},
            {"http://api.fixture-core.test:8443/", "api.fixture-core.test:8443"},
            {"http://api.fixture-core.test:443/", "api.fixture-core.test"},
            {"https://localhost/", "localhost"},
            {"ftp://api.fixture-core.test:443/", "api.fixture-core.test"},
            {"ftp://localhost:4010/", "localhost:4010"},
            {"http://127.0.0.1:4010/", "127.0.0.1:4010"},
            {"https:///items", ":443"},
            {"https:// /items", " "},
            {"/items", ":"}
          ] do
        assert {:error, %DisallowedHost{host: ^host}} = HTTP.request(:fixture_core, url: url)
      end

      assert Enum.map(rows(), & &1.outcome) == List.duplicate(:blocked, 12)
    end

    test "folds no letter outside ASCII, so no look-alike passes for an allowed host" do
      assert {:error, %DisallowedHost{host: "api.\u212Aelvin.test"}} =
               HTTP.request(:fixture_core, url: "https://API.\u212Aelvin.test/")

      assert [%Entry{host: "api.\u212Aelvin.test", outcome: :blocked}] = rows()
    end

    test "returns and writes valid text for a URL with bytes that are no UTF-8" do
      assert {:error, %DisallowedHost{host: "evil\uFFFD.test"}} =
               HTTP.request(:fixture_core, url: "https://evil\xE9.test/caf\xE9")

      assert [%Entry{host: "evil\uFFFD.test", path: "/caf\uFFFD", outcome: :blocked}] = rows()
    end
  end

  describe "request/2 and the options of Req" do
    test "refuses an option that it does not take, by its name alone, and sends nothing" do
      for name <- [
            :into,
            :http_errors,
            :decoders,
            :follow_redirects,
            :retry,
            :connect_options,
            :adapter,
            :plug,
            :finch,
            :unix_socket,
            :no_such_option
          ] do
        options = [{:url, "https://api.fixture-core.test/items"}, {name, "s3cret"}]
        error = assert_raise ArgumentError, fn -> HTTP.request(:fixture_core, options) end

        assert Exception.message(error) ==
                 "Lanternhall.Platform.HTTP takes no option [#{inspect(name)}]"
      end

      assert rows() == []
    end

    test "refuses a streamed body with no word of its source, and sends nothing" do
      text =
        try do
          HTTP.request(:fixture_core,
            method: :post,
            url: "https://api.fixture-core.test/items",
            body: Stream.map(["s3cret-in-stream"], & &1)
          )
        rescue
          error in ArgumentError -> Exception.format(:error, error, __STACKTRACE__)
        end

      assert text =~ "a body is sent whole"
      refute text =~ "s3cret"

      assert_raise ArgumentError, ~r/a body is sent whole/, fn ->
        HTTP.request(:fixture_core,
          method: :post,
          url: "https://api.fixture-core.test/items",
          body: File.stream!("upload")
        )
      end

      assert rows() == []
    end
  end

  describe "request/2 and secrets" do
    @describetag :capture_log

    setup do
      level = Logger.level()
      on_exit(fn -> Logger.configure(level: level) end)
      Logger.configure(level: :debug)
    end

    test "logs no query string" do
      Req.Test.expect(HTTP, fn conn ->
        assert conn.query_string == "token=s3cret-in-url&key=s3cret-in-params"
        Plug.Conn.send_resp(conn, 200, "")
      end)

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

    test "sends Authorization, Cookie and the marked headers, and shows none of them" do
      show_request_after_its_try()
      answer(200, "")

      log =
        capture_log(fn ->
          {:ok, _response} =
            HTTP.request(:fixture_core,
              url: "https://api.fixture-core.test/items",
              headers: [
                authorization: "s3cret-authorization",
                cookie: ["session=s3cret-cookie", "theme=s3cret-theme"],
                x_api_key: "s3cret-marked",
                x_user_key: "s3cret-marked-too",
                user_agent: "s3cret-agent",
                accept: "text/plain"
              ],
              sensitive_headers: ["X-Api-Key", "X-User-Key", "User-Agent"]
            )
        end)

      assert_received {:received, received}
      assert {"authorization", "s3cret-authorization"} in received
      assert {"cookie", "session=s3cret-cookie"} in received
      assert {"cookie", "theme=s3cret-theme"} in received
      assert {"x-api-key", "s3cret-marked"} in received
      assert {"x-user-key", "s3cret-marked-too"} in received
      assert {"user-agent", "s3cret-agent"} in received

      assert_received {:seen, seen}
      assert seen =~ "text/plain"
      refute seen =~ "s3cret"
      refute log =~ "s3cret"
      refute inspect(rows()) =~ "s3cret"
    end

    test "logs no body, and no header of the answer" do
      Req.Test.expect(HTTP, fn conn ->
        conn
        |> Plug.Conn.put_resp_header("set-cookie", "session=s3cret-in-header")
        |> Plug.Conn.send_resp(200, "s3cret-in-answer")
      end)

      log =
        capture_log(fn ->
          {:ok, _response} =
            HTTP.request(:fixture_core,
              method: :post,
              url: "https://api.fixture-core.test/items",
              body: "s3cret-in-body"
            )
        end)

      refute log =~ "s3cret"
      refute inspect(rows()) =~ "s3cret"
    end

    test "writes no user name, password or fragment of a URL" do
      answer(200, "")

      {:ok, _response} =
        HTTP.request(:fixture_core,
          url: "https://user:s3cret@api.fixture-core.test:443/items#s3cret"
        )

      assert [%Entry{host: "api.fixture-core.test", path: "/items"}] = rows()
    end

    test "hides a marked header whatever the spelling of its mark" do
      show_request_after_its_try()

      for {header, mark} <- [
            {:x_api_key, "x_api_key"},
            {:x_api_key, :x_api_key},
            {:x_api_key, "X-API-Key"},
            {"x_api_key", "x_api_key"},
            {"X_Api_Key", :x_api_key}
          ] do
        answer(200, "")

        {:ok, _response} =
          HTTP.request(:fixture_core,
            url: "https://api.fixture-core.test/items",
            headers: [{header, "s3cret-marked"}],
            sensitive_headers: [mark]
          )

        assert_received {:received, received}
        assert "s3cret-marked" in Enum.map(received, &elem(&1, 1))
        assert_received {:seen, seen}
        refute seen =~ "s3cret"
      end
    end

    test "returns an error of Mint without the header value, target or answer that it holds" do
      endpoint = LanternhallWeb.Endpoint.url()

      for {configured, options, reason} <- [
            {[],
             [url: endpoint <> "/", headers: [authorization: "Bearer s3cret-authorization\n"]],
             :invalid_header_value},
            {[], [url: endpoint <> "/s3cret path?token=s3cret-query"], :invalid_request_target},
            {[adapter: SurplusAnswerAdapter], [url: endpoint <> "/"], :unexpected_data}
          ] do
        configure([plug: nil] ++ configured)

        assert {:error, %Req.HTTPError{protocol: :http1, reason: ^reason} = error} =
                 HTTP.request(:fixture_core, options)

        assert Exception.message(error) =~ Atom.to_string(reason)
      end

      assert Enum.map(rows(), & &1.outcome) == List.duplicate(:transport_error, 3)
    end

    test "shows no hidden header and no sensitive path of a call that gets no answer" do
      Logger.metadata(origin: "oban:42")
      show_request_after_its_try()
      Req.Test.expect(HTTP, &Req.Test.transport_error(&1, :timeout))

      {:error, %Req.TransportError{}} =
        HTTP.request(:fixture_core,
          method: :post,
          url: "https://api.fixture-core.test/calendar/s3cret-in-path.ics?key=s3cret-in-url",
          sensitive_path: true,
          body: "abc",
          headers: [cookie: "session=s3cret-cookie"]
        )

      assert_received {:seen, seen}
      refute seen =~ "s3cret-cookie"

      assert [
               %Entry{
                 path: "[redacted]",
                 outcome: :transport_error,
                 request_bytes: 3,
                 origin: "oban:42"
               }
             ] = rows()
    end

    test "sends the header of the auth option and shows no token of it" do
      show_request_after_its_try()

      for {auth, sent} <- [
            {{:bearer, "s3cret-bearer"}, "Bearer s3cret-bearer"},
            {"s3cret-with-no-scheme", "s3cret-with-no-scheme"}
          ] do
        answer(200, "")

        {:ok, _response} =
          HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items", auth: auth)

        assert_received {:received, received}
        assert for({"authorization", value} <- received, do: value) == [sent]
        assert_received {:seen, seen}
        refute seen =~ "s3cret"
        refute seen =~ "authorization"
      end
    end

    test "returns an error with no part of a JSON body that holds a byte that is no UTF-8, and sends nothing" do
      assert HTTP.request(:fixture_core,
               method: :post,
               url: "https://api.fixture-core.test/items",
               json: %{note: "s3cret caf\xE9"}
             ) == {:error, %RuntimeError{message: "encoding the request body as JSON failed"}}

      assert rows() == []
    end

    test "shows no hidden header in the report of a call that crashes before it is sent" do
      report =
        try do
          HTTP.request(:fixture_core,
            url: "https://api.fixture-core.test/items",
            headers: [cookie: "session=s3cret-cookie"],
            auth: :no_such_kind
          )
        rescue
          error -> Exception.format(:error, error, __STACKTRACE__)
        end

      assert report =~ "%Req.Request{"
      refute report =~ "s3cret"
    end
  end
end
