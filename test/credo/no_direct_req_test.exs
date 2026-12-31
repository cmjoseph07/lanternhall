Code.require_file("../../credo/no_direct_req.ex", __DIR__)

defmodule Lanternhall.Credo.NoDirectReqTest do
  use Credo.Test.Case

  alias Credo.CLI.Output.Shell
  alias Lanternhall.Credo.NoDirectReq

  setup_all do
    _started_or_running = Credo.Application.start(nil, nil)
    :ok
  end

  test "reports a call of Req" do
    """
    defmodule Lanternhall.Fixture do
      def items, do: Req.get("https://api.fixture-core.test/items")
    end
    """
    |> to_source_file()
    |> run_check(NoDirectReq)
    |> assert_issue(fn issue ->
      assert issue.trigger == "Req"
      assert issue.line_no == 2
      assert issue.message =~ "Lanternhall.Platform.HTTP.request/2"
    end)
  end

  test "reports a capture, an alias, an import and a request that is run by hand" do
    """
    defmodule Lanternhall.Fixture do
      alias Req, as: Client
      import Req, only: [post: 2]

      def items, do: Enum.map(["https://api.fixture-core.test/items"], &Req.get/1)
      def item, do: Client.get("https://api.fixture-core.test/items/1")
      def raw, do: Req.Request.run_request(%Req.Request{})
    end
    """
    |> to_source_file()
    |> run_check(NoDirectReq)
    |> assert_issues(fn issues ->
      assert issues |> Enum.map(&{&1.line_no, &1.trigger}) |> Enum.sort() == [
               {2, "Req"},
               {3, "Req"},
               {5, "Req"},
               {7, "Req.Request"},
               {7, "Req.Request"}
             ]
    end)
  end

  test "leaves the app's client, Req's test stubs and Req's results alone" do
    """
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
    |> to_source_file()
    |> run_check(NoDirectReq)
    |> refute_issues()
  end

  @tag :tmp_dir
  test "the repo's Credo config holds every file to the check, but for the app's client",
       %{tmp_dir: tmp_dir} do
    probe = Path.join(tmp_dir, "probe.ex")

    File.write!(probe, """
    defmodule Lanternhall.Probe do
      def items, do: Req.get("https://api.fixture-core.test/items")
    end
    """)

    test = self()

    Shell.suppress_output(fn ->
      send(
        test,
        {:ran,
         Credo.run([
           "--only",
           inspect(NoDirectReq),
           "--mute-exit-status",
           probe,
           "lib/lanternhall/platform/http.ex"
         ])}
      )
    end)

    assert_received {:ran, exec}

    assert [%Credo.Issue{check: NoDirectReq, filename: filename, line_no: 2}] =
             Credo.Execution.get_issues(exec)

    assert Path.basename(filename) == "probe.ex"
  end
end
