defmodule Lanternhall.Repo.Migrations.IndexCallLogHost do
  use Ecto.Migration

  def change do
    create index(:call_log, [:host])
  end
end
