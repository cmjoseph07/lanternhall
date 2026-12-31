defmodule Lanternhall.ObanTest do
  use Lanternhall.DataCase

  alias Lanternhall.Fixtures.Features.Worker

  test "a job goes into the app's database and runs from there" do
    {:ok, _job} = Oban.insert(Worker.new(%{}))

    assert %{success: 1, failure: 0} = Oban.drain_queue(queue: :default)
  end
end
