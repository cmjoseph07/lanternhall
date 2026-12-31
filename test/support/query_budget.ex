defmodule Lanternhall.QueryBudget do
  @moduledoc false

  import ExUnit.Assertions

  @event [:lanternhall, :repo, :query]

  @spec assert_max_queries(non_neg_integer(), (-> result)) :: result when result: var
  def assert_max_queries(max, fun) when is_integer(max) and max >= 0 and is_function(fun, 0) do
    handler = {__MODULE__, make_ref()}
    :ok = :telemetry.attach(handler, @event, &__MODULE__.report/4, {self(), handler})

    try do
      result = fun.()
      queries = reported(handler)

      assert length(queries) <= max,
             "query budget #{max}, got #{length(queries)}:\n\n" <> Enum.join(queries, "\n")

      result
    after
      :telemetry.detach(handler)
    end
  end

  @spec report([atom()], map(), map(), {pid(), term()}) :: :ok
  def report(_event, _measurements, %{query: query}, {test, handler}) do
    if test in [self() | Process.get(:"$callers", [])], do: send(test, {handler, query})
    :ok
  end

  defp reported(handler) do
    receive do
      {^handler, query} -> [query | reported(handler)]
    after
      0 -> []
    end
  end
end
