defmodule Lanternhall.Fixtures.CredentialStore do
  @moduledoc false

  alias Lanternhall.Platform.Credentials
  alias Lanternhall.Repo

  def value(name) do
    with {:ok, hidden_value} <- Credentials.fetch(name), do: {:ok, hidden_value.(:reveal)}
  end

  def refuse(statement) when statement in ["INSERT", "DELETE"] do
    Repo.query!("""
    CREATE TRIGGER refuse_credentials BEFORE #{statement} ON credentials
    BEGIN SELECT RAISE(ABORT, 'refused by the test'); END
    """)
  end

  def allow, do: Repo.query!("DROP TRIGGER refuse_credentials")
end
