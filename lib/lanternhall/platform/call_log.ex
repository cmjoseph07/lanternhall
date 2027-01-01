defmodule Lanternhall.Platform.CallLog do
  @moduledoc false

  import Ecto.Query

  alias Lanternhall.Platform.CallLog.Entry
  alias Lanternhall.Repo

  @retention_days 30
  @prune_chunk 1_000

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

  @type filter :: [{:host, String.t()} | {:outcome, Entry.outcome()}]

  @spec record(call(), DateTime.t()) :: Entry.t()
  def record(call, now) do
    %Entry{inserted_at: now}
    |> Entry.changeset(call)
    |> Repo.insert!()
  end

  @spec outcomes() :: [Entry.outcome()]
  def outcomes, do: Ecto.Enum.values(Entry, :outcome)

  @spec list(filter(), pos_integer()) :: [Entry.t()]
  def list(filter, limit) do
    Entry
    |> where(^filter)
    |> order_by(desc: :id)
    |> limit(^limit)
    |> Repo.all()
  end

  @spec hosts() :: [String.t()]
  def hosts do
    Repo.all(from entry in Entry, distinct: true, select: entry.host, order_by: entry.host)
  end

  @spec prune(DateTime.t()) :: :ok
  def prune(now) do
    cutoff = DateTime.add(now, -@retention_days, :day)

    old_ids =
      from entry in Entry,
        where: entry.inserted_at < ^cutoff,
        select: entry.id,
        limit: @prune_chunk

    prune_chunks(from(entry in Entry, where: entry.id in subquery(old_ids)))
  end

  defp prune_chunks(chunk) do
    case Repo.delete_all(chunk) do
      {@prune_chunk, nil} -> prune_chunks(chunk)
      {_fewer, nil} -> :ok
    end
  end
end
