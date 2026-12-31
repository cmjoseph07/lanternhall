defmodule Lanternhall.Platform.CallLog.PruneWorker do
  @moduledoc false

  use Oban.Worker

  alias Lanternhall.Platform.CallLog

  @impl true
  def perform(%Oban.Job{}), do: CallLog.prune(DateTime.utc_now())
end
