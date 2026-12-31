defmodule Lanternhall.Platform.HTTP.DisallowedHost do
  @moduledoc false

  defexception [:host]

  @type t :: %__MODULE__{host: String.t()}

  @impl true
  def message(%__MODULE__{host: host}), do: "#{host} is not on the outbound allowlist"
end
