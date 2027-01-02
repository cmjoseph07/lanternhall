defmodule Lanternhall.Repo.Migrations.CreateCredentials do
  use Ecto.Migration

  def change do
    create table(:credentials, options: "STRICT") do
      add :name, :string, null: false
      add :feature, :string, null: false
      add :value, :binary, null: false

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:credentials, [:name])
  end
end
