defmodule Lanternhall.QueryBudgetTest do
  use ExUnit.Case, async: true

  import Lanternhall.QueryBudget

  alias Ecto.Adapters.SQL.Sandbox
  alias Lanternhall.Repo

  @event [:lanternhall, :repo, :query]

  setup do
    :ok = Sandbox.checkout(Repo)
  end

  defp attached do
    for %{id: {Lanternhall.QueryBudget, _ref} = id} <- :telemetry.list_handlers(@event), do: id
  end

  test "passes at the budget and returns what the function returns" do
    result =
      assert_max_queries(2, fn ->
        Repo.query!("SELECT 1")
        Repo.query!("SELECT 2")
        :done
      end)

    assert result == :done
  end

  test "fails above the budget and lists the queries in the order they ran" do
    error =
      assert_raise ExUnit.AssertionError, fn ->
        assert_max_queries(1, fn ->
          Repo.query!("SELECT 1")
          Repo.query!("SELECT 2")
        end)
      end

    assert error.message == "query budget 1, got 2:\n\nSELECT 1\nSELECT 2"
  end

  test "counts the queries of a process that works for the test" do
    error =
      assert_raise ExUnit.AssertionError, fn ->
        assert_max_queries(0, fn ->
          fn -> Repo.query!("SELECT 3") end |> Task.async() |> Task.await()
        end)
      end

    assert error.message == "query budget 0, got 1:\n\nSELECT 3"
  end

  test "leaves out the queries of a process that does not work for the test" do
    assert_max_queries(0, fn ->
      {pid, ref} =
        spawn_monitor(fn -> :telemetry.execute(@event, %{}, %{query: "SELECT 4"}) end)

      assert_receive {:DOWN, ^ref, :process, ^pid, :normal}
    end)
  end

  test "leaves out the queries that ran before it" do
    Repo.query!("SELECT 5")

    assert_max_queries(0, fn -> :done end)
  end

  test "stops listening once the function has returned or raised" do
    assert_max_queries(0, fn -> :done end)
    assert_raise RuntimeError, fn -> assert_max_queries(0, fn -> raise "fixture" end) end

    assert attached() == []
  end
end
