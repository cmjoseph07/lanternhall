defmodule Lanternhall.Platform.CallLog.Entry do
  @moduledoc false

  use Ecto.Schema

  import Ecto.Changeset

  @type outcome :: :ok | :http_error | :transport_error | :blocked

  @type t :: %__MODULE__{
          id: integer() | nil,
          feature: String.t() | nil,
          method: String.t() | nil,
          host: String.t() | nil,
          path: String.t() | nil,
          status: integer() | nil,
          outcome: outcome() | nil,
          duration_ms: integer() | nil,
          request_bytes: integer() | nil,
          response_bytes: integer() | nil,
          origin: String.t() | nil,
          inserted_at: DateTime.t() | nil
        }

  @optional [:status, :origin]
  @required [
    :feature,
    :method,
    :host,
    :path,
    :outcome,
    :duration_ms,
    :request_bytes,
    :response_bytes
  ]

  schema "call_log" do
    field :feature, :string
    field :method, :string
    field :host, :string
    field :path, :string
    field :status, :integer
    field :outcome, Ecto.Enum, values: [:ok, :http_error, :transport_error, :blocked]
    field :duration_ms, :integer
    field :request_bytes, :integer
    field :response_bytes, :integer
    field :origin, :string
    field :inserted_at, :utc_datetime_usec
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(entry, call) do
    entry
    |> cast(call, @required ++ @optional)
    |> validate_required(@required)
  end
end
