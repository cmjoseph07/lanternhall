defmodule Lanternhall.Credo.NoDirectReqTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  alias Credo.Check.Warning.ForbiddenModule
  alias Credo.CLI.Output.Shell

  setup_all do
    _started_or_running = Credo.Application.start(nil, nil)
    :ok
  end

  test "reports a call of Req" do
    call = """
    defmodule Lanternhall.Fixture do
      def items, do: Req.get("https://api.fixture-core.test/items")
    end
    """

    assert [%Credo.Issue{trigger: "Req", line_no: 2, message: message}] = issues(call)
    assert message =~ "Lanternhall.Platform.HTTP.request/2"
  end

  test "reports a capture, an alias, an import and a request that is run by hand" do
    uses = """
    defmodule Lanternhall.Fixture do
      alias Req, as: Client
      import Req, only: [post: 2]

      def items, do: Enum.map(["https://api.fixture-core.test/items"], &Req.get/1)
      def item, do: Client.get("https://api.fixture-core.test/items/1")
      def raw, do: Req.Request.run_request(%Req.Request{})
    end
    """

    assert uses |> issues() |> Enum.map(&{&1.line_no, &1.trigger}) |> Enum.sort() == [
             {2, "Req"},
             {3, "Req"},
             {5, "Req"},
             {7, "Req.Request"},
             {7, "Req.Request"}
           ]
  end

  test "leaves the app's client, Req's test stubs and Req's results alone" do
    uses = """
    defmodule Lanternhall.Fixture do
      alias Lanternhall.Platform.HTTP

      def items do
        Req.Test.stub(HTTP, &Req.Test.json(&1, %{}))

        case HTTP.request(:fixture_core, url: "https://api.fixture-core.test/items") do
          {:ok, %Req.Response{body: body}} -> body
          {:error, %Req.TransportError{}} -> nil
        end
      end
    end
    """

    assert issues(uses) == []
  end

  test "stands beside the refusal of Jason, and does not replace it" do
    call = """
    defmodule Lanternhall.Fixture do
      def text, do: Jason.encode!(%{items: 2})
    end
    """

    assert [%Credo.Issue{trigger: "Jason", line_no: 2}] = issues(call)
  end

  for path <- [
        "lib/lanternhall/platform/call_log.ex",
        "lib/lanternhall_web/router.ex",
        "test/lanternhall/platform/http_test.exs"
      ] do
    test "the repo's Credo config fails the gate on a call of Req in #{path}" do
      call = """
      defmodule Lanternhall.Probe do
        def items, do: Req.get("https://api.fixture-core.test/items")
      end
      """

      exec = run_repo_config(["--read-from-stdin", unquote(path)], call)

      assert [%Credo.Issue{check: ForbiddenModule, line_no: 2}] = Credo.Execution.get_issues(exec)
      assert Credo.Execution.get_exit_status(exec) > 0
    end
  end

  test "the repo's Credo config reads lib/ and test/, where the app's client alone may call Req" do
    exec = run_repo_config([], "")
    files = Enum.map(Credo.Execution.get_source_files(exec), & &1.filename)

    assert "lib/lanternhall_web/router.ex" in files
    assert "lib/lanternhall/platform/http.ex" in files
    assert "test/lanternhall/platform/http_test.exs" in files
    assert Credo.Execution.get_issues(exec) == []
  end

  defp issues(code) do
    ["--read-from-stdin", "lib/lanternhall/platform/call_log.ex"]
    |> run_repo_config(code)
    |> Credo.Execution.get_issues()
  end

  defp run_repo_config(arguments, input) do
    test = self()

    Shell.suppress_output(fn ->
      capture_io(input, fn ->
        send(test, {:ran, Credo.run(["--only", inspect(ForbiddenModule) | arguments])})
      end)
    end)

    assert_received {:ran, exec}
    exec
  end
end
