defmodule Lanternhall.Platform.CallLog do
  @moduledoc false

  alias Lanternhall.Platform.CallLog.Entry
  alias Lanternhall.Repo

  @type call :: %{
          required(:feature) => String.t(),
          required(:method) => String.t(),
          required(:host) => String.t(),
          required(:path) => String.t(),
          required(:outcome) => Entry.outcome(),
          required(:duration_ms) => non_neg_integer(),
          required(:request_bytes) => non_neg_integer(),
          required(:response_bytes) => non_neg_integer(),
          optional(:status) => integer() | nil,
          optional(:origin) => String.t() | nil
        }

  @spec record(call(), DateTime.t()) :: Entry.t()
  def record(call, now) do
    %Entry{inserted_at: now}
    |> Entry.changeset(call)
    |> Repo.insert!()
  end
end
