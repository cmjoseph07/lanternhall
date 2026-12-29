defmodule LanternhallWeb.ConnCaseTest do
  use LanternhallWeb.ConnCase

  alias Lanternhall.Repo

  test "a test module that asks to be async does not compile" do
    assert_raise ArgumentError, ~r/ConnCase cannot be async/, fn ->
      Code.compile_quoted(
        quote do
          defmodule AsyncOnConnCase do
            use LanternhallWeb.ConnCase, async: true
          end
        end
      )
    end
  end

  test "any process can use the test's database connection" do
    agent = start_supervised!({Agent, fn -> Repo.query!("SELECT 1").rows end})

    assert Agent.get(agent, & &1) == [[1]]
  end
end
