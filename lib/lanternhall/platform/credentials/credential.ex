defmodule Lanternhall.Platform.Credentials.Credential do
  @moduledoc false

  use Ecto.Schema

  @type t :: %__MODULE__{
          id: integer() | nil,
          name: String.t() | nil,
          feature: String.t() | nil,
          value: binary() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "credentials" do
    field :name, :string
    field :feature, :string
    field :value, :binary, redact: true

    timestamps(type: :utc_datetime_usec)
  end
end
