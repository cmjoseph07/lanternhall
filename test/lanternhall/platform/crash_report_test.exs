defmodule Lanternhall.Platform.CrashReportTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import LanternhallWeb.ConnCase, only: [put_log_level: 2]

  require Logger

  @secret "s3cr3t-value"

  setup context do
    put_log_level(context, :debug)
  end

  defp log_of_crash(start) do
    capture_log(fn ->
      {:ok, pid} = start.()
      ref = Process.monitor(pid)
      assert_receive {:DOWN, ^ref, :process, ^pid, _reason}
    end)
  end

  test "of a server names the call and its arity, with no argument, message or state" do
    log =
      log_of_crash(fn ->
        {:ok, pid} = Agent.start(fn -> "state " <> @secret end)
        :ok = Agent.cast(pid, String, :no_such_function, ["message " <> @secret])
        {:ok, pid}
      end)

    assert log =~ "** (UndefinedFunctionError)"
    assert log =~ "String.no_such_function/2\n"
    assert log =~ ~s(Last message: "[FILTERED]")
    assert log =~ ~s(State: "[FILTERED]")
    refute log =~ @secret
  end

  test "of a task names the call and its arity, with no argument" do
    log = log_of_crash(fn -> Task.start(String, :no_such_function, [@secret]) end)

    assert log =~ "** (UndefinedFunctionError)"
    assert log =~ "String.no_such_function/1\n"
    assert log =~ ~s(Args: "[FILTERED]")
    refute log =~ @secret
  end

  test "of a server that stops with a reason alone keeps the reason, and shows no state" do
    log =
      log_of_crash(fn ->
        {:ok, pid} = Agent.start(fn -> "state " <> @secret end)
        :ok = Agent.stop(pid, :lost)
        {:ok, pid}
      end)

    assert log =~ "** (stop) :lost"
    assert log =~ ~s(State: "[FILTERED]")
    refute log =~ @secret
  end

  test "of a function of the VM that refuses its argument shows the arity alone" do
    log = log_of_crash(fn -> Task.start(String, :to_integer, [@secret]) end)

    assert log =~ "** (ArgumentError)"
    assert log =~ ":erlang.binary_to_integer/1\n"
    refute log =~ @secret
  end

  test "of a task hides the arguments at the log level of prod too", context do
    put_log_level(context, :info)
    log = log_of_crash(fn -> Task.start(String, :no_such_function, [@secret]) end)

    assert log =~ ~s(Args: "[FILTERED]")
    refute log =~ @secret
  end

  test "leaves every other report as it is" do
    assert capture_log(fn -> Logger.error(note: :lost) end) =~ "[note: :lost]"
    assert capture_log(fn -> Logger.error(%{reason: :lost}) end) =~ "[reason: :lost]"
  end

  test "leaves an error that is logged as a struct as it is" do
    log = capture_log(fn -> Logger.error(%File.Error{reason: :enoent, path: "/lost"}) end)

    assert log =~ ~s(path: "/lost")
    refute log =~ "Failure while translating"
  end
end
