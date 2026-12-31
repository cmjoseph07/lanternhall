defmodule Lanternhall.Platform.Palette.Entry do
  @moduledoc false

  alias Lanternhall.Platform.Feature

  @enforce_keys [:id, :label, :group, :action]
  defstruct [:id, :label, :group, :action, keywords: []]

  @type action :: {:navigate, String.t()} | {:event, Feature.id(), String.t()}

  @type t :: %__MODULE__{
          id: String.t(),
          label: String.t(),
          group: String.t(),
          keywords: [String.t()],
          action: action()
        }
end
