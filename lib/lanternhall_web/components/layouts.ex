defmodule LanternhallWeb.Layouts do
  use LanternhallWeb, :html

  alias Lanternhall.Platform.Features
  alias LanternhallWeb.Nav

  embed_templates "layouts/*"

  attr :page_title, :string, required: true
  attr :nonce, :string, required: true

  def head_tags(assigns) do
    ~H"""
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <meta name="theme-color" content="" />
    <.live_title
      default="Lanternhall"
      suffix={@page_title && " · Lanternhall"}
      phx-no-format
    >{@page_title}</.live_title>
    <link rel="icon" href={~p"/images/favicon-32.png"} sizes="32x32" type="image/png" />
    <link rel="icon" href={~p"/images/favicon.svg"} type="image/svg+xml" />
    <link rel="apple-touch-icon" href={~p"/images/apple-touch-icon.png"} />
    <link rel="manifest" href="/manifest.webmanifest" />
    <link phx-track-static rel="stylesheet" href={~p"/assets/css/app.css"} />
    <.theme_script nonce={@nonce} />
    """
  end

  attr :socket, Phoenix.LiveView.Socket, required: true
  attr :flash, :map, required: true
  attr :title, :string, required: true
  attr :current_path, :string, required: true
  attr :wide, :boolean, default: false
  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <div class="grid min-h-dvh grid-cols-[11rem_minmax(0,1fr)] grid-rows-[3rem_minmax(0,1fr)]">
      <.top_bar title={@title}>
        <.palette_hint />
        <.theme_toggle />
      </.top_bar>
      <Nav.nav pages={Features.nav_pages()} current_path={@current_path} />
      <main class="min-w-0 p-6">
        <div class={["space-y-4", if(@wide, do: "max-w-6xl", else: "max-w-3xl")]}>
          {render_slot(@inner_block)}
        </div>
      </main>
    </div>

    {live_render(@socket, LanternhallWeb.Platform.PaletteLive, id: "palette", sticky: true)}
    <.flash_group flash={@flash} />
    """
  end

  attr :title, :string, required: true
  slot :inner_block

  def top_bar(assigns) do
    ~H"""
    <header class="sticky top-0 z-40 col-span-full flex h-12 items-center gap-3 border-b border-base-300 bg-base-200 px-4">
      <.link
        navigate={~p"/"}
        aria-label="Lanternhall"
        class="rounded-field focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"
      >
        <.logo_mark class="size-7" />
      </.link>
      <h1 class="min-w-0 flex-1 truncate text-sm font-semibold">{@title}</h1>
      {render_slot(@inner_block)}
    </header>
    """
  end

  defp palette_hint(assigns) do
    ~H"""
    <div
      id="palette-hint"
      class="hidden items-center gap-1 text-base-content/70 [[data-platform]_&]:flex"
    >
      <span class="sr-only">Command palette</span>
      <kbd class="kbd kbd-sm [[data-platform=other]_&]:hidden">⌘</kbd>
      <kbd class="kbd kbd-sm [[data-platform=mac]_&]:hidden">Ctrl</kbd>
      <kbd class="kbd kbd-sm">K</kbd>
    </div>
    """
  end

  attr :flash, :map, required: true

  def flash_group(assigns) do
    ~H"""
    <div
      id="flash-group"
      aria-live="polite"
      class="toast toast-top toast-end top-14 end-4 z-50"
    >
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />
      <.reconnect_notice
        id="client-error"
        while=".phx-client-error"
        title="Can't reach Lanternhall"
      />
      <.reconnect_notice
        id="server-error"
        while=".phx-server-error"
        title="This page ran into an error"
      />
    </div>
    """
  end

  attr :id, :string, required: true
  attr :while, :string, required: true
  attr :title, :string, required: true

  defp reconnect_notice(assigns) do
    ~H"""
    <.flash
      id={@id}
      kind={:error}
      title={@title}
      phx-disconnected={
        show("#{@while} ##{@id}")
        |> JS.remove_attribute("hidden", to: "#{@while} ##{@id}")
      }
      phx-connected={hide("##{@id}") |> JS.set_attribute({"hidden", ""})}
      hidden
    >
      Attempting to reconnect
      <.icon name="hero-arrow-path-micro" class="ml-1 size-4 motion-safe:animate-spin" />
    </.flash>
    """
  end

  # Inlined rather than bundled into app.js, which is deferred and would run after
  # first paint.
  @theme_script_path Path.expand("../../../assets/js/theme.js", __DIR__)
  @external_resource @theme_script_path
  @theme_script File.read!(@theme_script_path)

  attr :nonce, :string, required: true, doc: "the request's CSP nonce"

  def theme_script(assigns) do
    assigns = assign(assigns, :source, raw(@theme_script))

    ~H"""
    <script nonce={@nonce}>
      <%= @source %>
    </script>
    """
  end

  def theme_toggle(assigns) do
    ~H"""
    <div
      id="theme-toggle"
      phx-hook=".ThemeToggle"
      phx-update="ignore"
      role="group"
      aria-label="Theme"
      class="relative flex rounded-full bg-base-300 p-0.5"
    >
      <div
        aria-hidden="true"
        class="absolute top-0.5 left-0.5 size-8 rounded-full bg-primary motion-safe:transition-transform [[data-theme-choice=light]_&]:translate-x-8 [[data-theme-choice=dark]_&]:translate-x-16"
      />
      <button
        :for={
          {choice, label, icon, selected} <- [
            {"system", "System theme", "hero-computer-desktop-micro",
             "[[data-theme-choice=system]_&]:text-primary-content! [[data-theme-choice=system]_&]:outline-primary-content"},
            {"light", "Light theme", "hero-sun-micro",
             "[[data-theme-choice=light]_&]:text-primary-content! [[data-theme-choice=light]_&]:outline-primary-content"},
            {"dark", "Dark theme", "hero-moon-micro",
             "[[data-theme-choice=dark]_&]:text-primary-content! [[data-theme-choice=dark]_&]:outline-primary-content"}
          ]
        }
        type="button"
        data-phx-theme={choice}
        aria-label={label}
        phx-click={JS.dispatch("phx:platform:theme-#{choice}")}
        class={[
          "relative flex size-8 cursor-pointer items-center justify-center rounded-full",
          "text-base-content/70 hover:text-base-content motion-safe:transition-colors",
          "focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-primary",
          selected
        ]}
      >
        <.icon name={icon} class="size-4" />
      </button>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".ThemeToggle">
      export default {
        mounted() {
          const root = document.documentElement
          this.sync = () => {
            const choice = root.getAttribute("data-theme-choice")
            for (const button of this.el.querySelectorAll("button[data-phx-theme]")) {
              button.setAttribute("aria-pressed", String(button.dataset.phxTheme === choice))
            }
          }
          this.observer = new MutationObserver(this.sync)
          this.observer.observe(root, { attributes: true, attributeFilter: ["data-theme-choice"] })
          this.sync()
        },
        destroyed() {
          this.observer.disconnect()
        },
      }
    </script>
    """
  end

  # The logo is inlined rather than loaded with <img>, so its `currentColor`
  # wordmark follows the theme's text color.
  @logo_path Path.expand("../../../priv/static/images/logo.svg", __DIR__)
  @external_resource @logo_path
  @logo_svg @logo_path |> File.read!() |> String.replace(~r/\s*<!--.*?-->/s, "")

  attr :id, :string, required: true
  attr :class, :any, default: nil

  def logo(assigns) do
    assigns = assign(assigns, :svg, raw(@logo_svg))

    ~H"""
    <span id={@id} role="img" aria-label="Lanternhall" class={["block", @class]}>{@svg}</span>
    """
  end

  @logo_mark_path Path.expand("../../../priv/static/images/logo-mark.svg", __DIR__)
  @external_resource @logo_mark_path
  @logo_mark_svg @logo_mark_path |> File.read!() |> String.replace(~r/\s*<!--.*?-->/s, "")

  attr :class, :any, default: nil

  defp logo_mark(assigns) do
    assigns = assign(assigns, :svg, raw(@logo_mark_svg))

    ~H"""
    <span aria-hidden="true" class={["block", @class]}>{@svg}</span>
    """
  end
end
