defmodule Lanternhall.Platform.Credentials do
  @moduledoc false

  import Ecto.Query

  require Logger

  alias Lanternhall.Platform.Credentials.Credential
  alias Lanternhall.Platform.{Feature, Features, Vault}
  alias Lanternhall.Repo
  alias Phoenix.PubSub

  @topic "credentials"

  @type listed :: %{
          name: String.t(),
          label: String.t(),
          help: String.t(),
          feature: Feature.id(),
          status: :set | :missing | :undecryptable,
          updated_at: DateTime.t() | nil
        }

  @type hidden_value :: (:reveal -> binary())

  @spec subscribe() :: :ok | {:error, term()}
  def subscribe, do: PubSub.subscribe(Lanternhall.PubSub, @topic)

  @spec list() :: [listed()]
  def list do
    stored = Map.new(Repo.all(Credential), &{&1.name, &1})
    Enum.map(Features.credentials(), &Map.merge(&1, state(stored[&1.name])))
  end

  @spec put(String.t(), binary()) ::
          :ok | {:error, :undeclared | :blank | :refused_by_database}
  def put(name, value) when is_binary(value) do
    with {:ok, feature} <- feature_that_needs(name),
         {:ok, value} <- trimmed(value) do
      Repo.insert!(
        %Credential{
          name: name,
          feature: Atom.to_string(feature),
          value: Vault.encrypt(value, name)
        },
        on_conflict: {:replace, [:feature, :value, :updated_at]},
        conflict_target: :name
      )

      broadcast(:set, name)
    end
  rescue
    error in [Exqlite.Error, DBConnection.ConnectionError] -> refused(name, error)
  end

  @spec delete(String.t()) :: :ok | {:error, :undeclared | :refused_by_database}
  def delete(name) do
    with {:ok, _feature} <- feature_that_needs(name) do
      case Repo.delete_all(from credential in Credential, where: credential.name == ^name) do
        {0, nil} -> :ok
        {1, nil} -> broadcast(:deleted, name)
      end
    end
  rescue
    error in [Exqlite.Error, DBConnection.ConnectionError] -> refused(name, error)
  end

  @spec fetch(String.t()) ::
          {:ok, hidden_value()} | {:error, :undeclared | :missing | :undecryptable}
  def fetch(name) do
    with {:ok, _feature} <- feature_that_needs(name),
         %Credential{} = stored <- Repo.get_by(Credential, name: name) || {:error, :missing},
         {:ok, value} <- decrypt(stored) do
      {:ok, fn :reveal -> value end}
    end
  end

  @spec fetch!(String.t()) :: hidden_value()
  def fetch!(name) do
    case fetch(name) do
      {:ok, hidden_value} -> hidden_value
      {:error, reason} -> raise "credential #{inspect(name)} is #{reason}"
    end
  end

  defp feature_that_needs(name) do
    case Enum.find(Features.credentials(), &(&1.name == name)) do
      nil -> {:error, :undeclared}
      %{feature: feature} -> {:ok, feature}
    end
  end

  defp trimmed(value) do
    case String.trim(value) do
      "" -> {:error, :blank}
      trimmed -> {:ok, trimmed}
    end
  end

  defp refused(name, error) do
    Logger.error("the database refused credential #{inspect(name)}: " <> Exception.message(error))

    {:error, :refused_by_database}
  end

  defp state(nil), do: %{status: :missing, updated_at: nil}

  defp state(%Credential{} = stored) do
    case decrypt(stored) do
      {:ok, _value} -> %{status: :set, updated_at: stored.updated_at}
      {:error, :undecryptable} -> %{status: :undecryptable, updated_at: stored.updated_at}
    end
  end

  defp decrypt(%Credential{name: name, value: encrypted}) do
    with :error <- Vault.decrypt(encrypted, name), do: {:error, :undecryptable}
  end

  defp broadcast(event, name),
    do: PubSub.broadcast!(Lanternhall.PubSub, @topic, {__MODULE__, event, name})
end
