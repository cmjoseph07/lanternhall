defmodule LanternhallWeb.Nav do
  @moduledoc false
  use LanternhallWeb, :html

  import Phoenix.LiveView, only: [attach_hook: 4]

  alias Phoenix.LiveView.Socket

  @spec on_mount(:default, map() | :not_mounted_at_router, map(), Socket.t()) ::
          {:cont, Socket.t()}
  def on_mount(:default, :not_mounted_at_router, _session, socket), do: {:cont, socket}

  def on_mount(:default, _params, _session, socket) do
    {:cont, attach_hook(socket, :current_path, :handle_params, &assign_current_path/3)}
  end

  defp assign_current_path(_params, uri, socket) do
    {:cont, assign(socket, :current_path, URI.parse(uri).path)}
  end

  attr :pages, :list, required: true
  attr :current_path, :string, required: true

  def nav(assigns) do
    assigns = assign(assigns, :entries, with_keys(assigns.pages))

    ~H"""
    <nav
      id="nav"
      phx-hook=".ShellKeys"
      aria-label="Main"
      class="sticky top-12 h-[calc(100dvh-3rem)] self-start overflow-y-auto border-r border-base-300 bg-base-200 p-2"
    >
      <ul class="space-y-0.5">
        <li :for={{key, page} <- @entries}>
          <.link
            navigate={page.path}
            aria-current={current(page.path, @current_path)}
            aria-keyshortcuts={key}
            class={[
              "group flex items-center gap-2 rounded-field px-2 py-1.5 text-sm",
              "text-base-content/70 hover:bg-base-300 hover:text-base-content",
              "motion-safe:transition-colors",
              "focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-primary",
              "aria-[current]:bg-base-100 aria-[current]:font-medium",
              "aria-[current]:text-base-content"
            ]}
          >
            <.icon name={page.icon} class="size-5 shrink-0 group-aria-[current]:text-primary" />
            <span class="min-w-0 flex-1 truncate">{page.label}</span>
            <kbd :if={key} aria-hidden="true" class="kbd kbd-sm">{key}</kbd>
          </.link>
          <ul
            :if={settings?(page) and current(page.path, @current_path)}
            id="settings-nav"
            class="mt-0.5 space-y-0.5"
          >
            <li :for={settings_page <- settings_pages()}>
              <.link
                navigate={settings_page.path}
                aria-current={current(settings_page.path, @current_path) == "page" && "page"}
                class={[
                  "block truncate rounded-field py-1 ps-9 pe-2 text-sm",
                  "text-base-content/70 hover:bg-base-300 hover:text-base-content",
                  "motion-safe:transition-colors",
                  "focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-primary",
                  "aria-[current=page]:font-medium aria-[current=page]:text-base-content"
                ]}
              >
                {settings_page.label}
              </.link>
            </li>
          </ul>
        </li>
      </ul>
    </nav>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".ShellKeys">
      export default {
        mounted() {
          this.followNumberKey = (event) => {
            const { key, target } = event
            if (!/^\d$/.test(key)) return
            if (event.repeat || this.modifierHeld(event)) return
            if (target.isContentEditable || target.matches("input, textarea, select")) return
            if (this.openLayers().length > 0) return
            const link = this.el.querySelector(`a[aria-keyshortcuts="${key}"]`)
            if (!link) return
            event.preventDefault()
            link.click()
          }
          this.closeTopLayer = (event) => {
            if (event.key !== "Escape" || event.isComposing) return
            if (event.repeat || this.modifierHeld(event)) return
            const top = this.openLayers().at(-1)
            if (!top) return
            event.preventDefault()
            this.liveSocket.execJS(top, top.dataset.layer)
          }
          window.addEventListener("keydown", this.followNumberKey)
          window.addEventListener("keydown", this.closeTopLayer)
        },
        destroyed() {
          window.removeEventListener("keydown", this.followNumberKey)
          window.removeEventListener("keydown", this.closeTopLayer)
        },
        modifierHeld(event) {
          return event.shiftKey || event.ctrlKey || event.altKey || event.metaKey
        },
        openLayers() {
          const layers = Array.from(document.querySelectorAll("[data-layer]"))
          return layers.filter((layer) => layer.checkVisibility())
        },
      }
    </script>
    """
  end

  defp with_keys(pages) do
    {entries, _next_key} =
      Enum.map_reduce(pages, 1, fn page, next_key ->
        cond do
          settings?(page) -> {{"0", page}, next_key}
          next_key <= 9 -> {{Integer.to_string(next_key), page}, next_key + 1}
          true -> {{nil, page}, next_key}
        end
      end)

    entries
  end

  defp current(path, current_path) do
    own = segments(path)
    current = segments(current_path)

    cond do
      own == current -> "page"
      own != [] and List.starts_with?(current, own) -> "true"
      true -> nil
    end
  end

  defp segments(path), do: String.split(path, "/", trim: true)

  defp settings?(page), do: page.path == ~p"/settings"

  defp settings_pages do
    [
      %{label: "Install", path: ~p"/settings"},
      %{label: "Credentials", path: ~p"/settings/credentials"},
      %{label: "Call log", path: ~p"/settings/call-log"}
    ]
  end
end
