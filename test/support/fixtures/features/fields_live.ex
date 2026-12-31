defmodule Lanternhall.Fixtures.Features.FieldsLive do
  @moduledoc false
  use LanternhallWeb, :live_view

  on_mount {LanternhallWeb.FeatureGate, :fixture_core}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app socket={@socket} flash={@flash} title="Fixture fields" current_path={@current_path}>
      <input id="fixture-input" type="text" aria-label="Fixture input" />
      <textarea id="fixture-textarea" aria-label="Fixture textarea"></textarea>
      <select id="fixture-select" aria-label="Fixture select">
        <option>none</option>
        <option>some</option>
      </select>
      <div id="fixture-editable" contenteditable="true" role="textbox" aria-label="Fixture editable">
      </div>
      <button
        id="fixture-layer-toggle"
        type="button"
        phx-click={JS.toggle_attribute({"hidden", ""}, to: "#fixture-layer")}
      >
        Toggle the layer
      </button>
      <div id="fixture-layer" data-layer={JS.set_attribute({"hidden", ""})} hidden>
        Fixture layer
      </div>
      <p :for={line <- 1..80}>Fixture line {line}</p>
      <a id="fixture-last-link" href="#fixture-input">Back to the first field</a>
    </Layouts.app>
    """
  end
end
