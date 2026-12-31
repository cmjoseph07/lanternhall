defmodule Lanternhall.Fixtures.Features.PersonalLive do
  @moduledoc false
  use LanternhallWeb, :live_view

  on_mount {LanternhallWeb.FeatureGate, :fixture_personal}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app socket={@socket} flash={@flash} title="Fixture personal" current_path={@current_path}>
      <p id="fixture-personal">Disabled fixture page</p>
    </Layouts.app>
    """
  end
end
