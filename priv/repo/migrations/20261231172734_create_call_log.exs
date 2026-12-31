defmodule Lanternhall.Repo.Migrations.CreateCallLog do
  use Ecto.Migration

  def change do
    create table(:call_log, options: "STRICT") do
      add :feature, :string, null: false
      add :method, :string, null: false
      add :host, :string, null: false
      add :path, :string, null: false
      add :status, :integer
      add :outcome, :string, null: false
      add :duration_ms, :integer, null: false
      add :request_bytes, :integer, null: false
      add :response_bytes, :integer, null: false
      add :origin, :string
      add :inserted_at, :utc_datetime_usec, null: false
    end
  end
end
