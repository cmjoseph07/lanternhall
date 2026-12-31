defmodule LanternhallWeb.Platform.PaletteLive do
  use LanternhallWeb, :live_view

  alias Lanternhall.Platform.Palette
  alias Lanternhall.Platform.Palette.Entry

  @impl true
  def mount(:not_mounted_at_router, _session, socket) do
    {:ok, socket |> assign(:index, Palette.index()) |> closed()}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id="palette-root" phx-hook=".Palette" class="contents">
      <div
        :if={@open?}
        id="palette-dialog"
        role="dialog"
        aria-modal="true"
        aria-label="Command palette"
        data-layer={JS.push("close")}
        class="fixed inset-0 z-50 flex items-start justify-center bg-black/50 p-4 pt-[12dvh]"
      >
        <.focus_wrap
          id="palette-panel"
          phx-click-away="close"
          class="flex max-h-full w-full max-w-xl flex-col rounded-box border border-base-content/20 bg-base-100 shadow-2xl"
        >
          <.form
            for={@form}
            id="palette-form"
            phx-change="search"
            phx-submit="run"
            class="relative p-2"
          >
            <.icon
              name="hero-magnifying-glass-micro"
              class="pointer-events-none absolute top-1/2 left-5 size-4 -translate-y-1/2 text-base-content/70"
            />
            <input
              id="palette-input"
              name={@form[:query].name}
              value={@form[:query].value}
              type="text"
              role="combobox"
              aria-label="Search pages and commands"
              aria-autocomplete="list"
              aria-controls="palette-results"
              aria-expanded={to_string(@results != [])}
              aria-activedescendant={@results != [] && "palette-option-#{@active}"}
              autocomplete="off"
              autocapitalize="off"
              spellcheck="false"
              maxlength={max_query_length()}
              placeholder="Search pages and commands"
              class="w-full rounded-field bg-base-200 py-2 ps-9 pe-3 text-sm placeholder:text-base-content/70 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-primary"
            />
          </.form>
          <ul
            id="palette-results"
            role="listbox"
            aria-label="Pages and commands"
            hidden={@results == []}
            class="max-h-96 min-h-0 shrink overflow-y-auto overscroll-contain px-2 pb-2"
          >
            <li
              :for={{entry, position} <- Enum.with_index(@results)}
              id={"palette-option-#{position}"}
              role="option"
              aria-selected={to_string(position == @active)}
              phx-click={JS.push("run", value: %{position: position})}
              class="flex cursor-pointer items-center gap-3 rounded-field border-l-2 border-transparent px-3 py-2 text-sm hover:bg-base-content/5 aria-selected:border-primary aria-selected:bg-base-content/10"
            >
              <span class="min-w-0 flex-1 truncate">{entry.label}</span>
              <span class="shrink-0 text-xs text-base-content/70">{entry.group}</span>
            </li>
          </ul>
          <p id="palette-empty" role="status" class="text-center text-sm text-base-content/70">
            <span :if={@results == []} class="block px-3 pt-4 pb-6">No matches</span>
          </p>
          <div class="flex items-center gap-4 border-t border-base-300 px-3 py-2 text-xs text-base-content/70">
            <span class="flex items-center gap-1">
              <kbd class="kbd kbd-sm">↑</kbd>
              <kbd class="kbd kbd-sm">↓</kbd> Move
            </span>
            <span class="flex items-center gap-1"><kbd class="kbd kbd-sm">Enter</kbd> Run</span>
            <span class="flex items-center gap-1"><kbd class="kbd kbd-sm">Esc</kbd> Close</span>
          </div>
        </.focus_wrap>
      </div>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".Palette">
      export default {
        mounted() {
          this.opener = null
          this.toggleOnChord = (event) => {
            const mac = document.documentElement.dataset.platform === "mac"
            const held = mac ? event.metaKey && !event.ctrlKey : event.ctrlKey && !event.metaKey
            if (!held || event.altKey || event.shiftKey || event.key.toLowerCase() !== "k") return
            event.preventDefault()
            if (event.repeat) return
            if (!this.dialog()) this.opener = document.activeElement
            this.js().push(this.el, "toggle")
          }
          window.addEventListener("keydown", this.toggleOnChord)
          this.closeOnNavigate = () => {
            if (this.dialog()) this.js().push(this.el, "close")
          }
          window.addEventListener("phx:navigate", this.closeOnNavigate)
          this.el.addEventListener("keydown", (event) => {
            const move = { ArrowDown: "next", ArrowUp: "previous" }[event.key]
            if (!move || event.isComposing) return
            if (event.shiftKey || event.ctrlKey || event.altKey || event.metaKey) return
            event.preventDefault()
            this.js().push(this.el, move)
          })
          this.el.addEventListener("mousedown", (event) => {
            if (!event.target.closest("input")) event.preventDefault()
          })
          this.el.addEventListener("input", () => {
            clearTimeout(this.typingPause)
            this.typingPause = setTimeout(() => this.js().push(this.el, "search_dynamic"), 50)
          })
        },
        updated() {
          if (this.dialog()) {
            this.el.querySelector("[aria-selected=true]")?.scrollIntoView({ block: "nearest" })
          } else {
            clearTimeout(this.typingPause)
            this.opener?.focus()
            this.opener = null
          }
        },
        destroyed() {
          window.removeEventListener("keydown", this.toggleOnChord)
          window.removeEventListener("phx:navigate", this.closeOnNavigate)
        },
        dialog() {
          return this.el.querySelector("[role=dialog]")
        },
      }
    </script>
    """
  end

  @impl true
  def handle_event("toggle", _params, %{assigns: %{open?: false}} = socket),
    do: {:noreply, socket |> assign(:open?, true) |> search("")}

  def handle_event("toggle", _params, socket), do: {:noreply, closed(socket)}
  def handle_event(_event, _params, %{assigns: %{open?: false}} = socket), do: {:noreply, socket}
  def handle_event("close", _params, socket), do: {:noreply, closed(socket)}

  def handle_event("search", %{"query" => query}, socket) when is_binary(query),
    do: {:noreply, search(socket, String.slice(query, 0, max_query_length()))}

  def handle_event("search_dynamic", _params, socket), do: {:noreply, search_dynamic(socket)}
  def handle_event("next", _params, socket), do: {:noreply, move(socket, 1)}
  def handle_event("previous", _params, socket), do: {:noreply, move(socket, -1)}

  def handle_event("run", %{"position" => position}, socket),
    do: {:noreply, run(socket, entry_at(socket.assigns.results, position))}

  def handle_event("run", %{"query" => _query}, socket),
    do: {:noreply, run(socket, entry_at(socket.assigns.results, socket.assigns.active))}

  @impl true
  def handle_info({:navigate_after_close, path}, socket),
    do: {:noreply, push_navigate(socket, to: path)}

  defp max_query_length, do: 100

  defp closed(socket) do
    assign(socket,
      open?: false,
      form: to_form(%{"query" => ""}),
      dynamic: [],
      results: [],
      active: 0
    )
  end

  defp search(socket, query) do
    assign(socket,
      form: to_form(%{"query" => query}),
      results: Palette.search(socket.assigns.index, socket.assigns.dynamic, query),
      active: 0
    )
  end

  defp search_dynamic(socket) do
    %{index: index, form: form, results: listed, active: active} = socket.assigns
    query = form[:query].value
    moved_to = active > 0 && Enum.at(listed, active)
    dynamic = Palette.dynamic(query)
    results = Palette.search(index, dynamic, query)

    assign(socket,
      dynamic: dynamic,
      results: results,
      active: Enum.find_index(results, &(&1 == moved_to)) || 0
    )
  end

  defp move(socket, by) do
    last = length(socket.assigns.results) - 1

    assign(socket, :active, (socket.assigns.active + by) |> min(last) |> max(0))
  end

  defp entry_at(results, position) when is_integer(position) and position >= 0,
    do: Enum.at(results, position)

  defp entry_at(_results, _position), do: nil

  defp run(socket, nil), do: socket

  defp run(socket, %Entry{action: {:navigate, path}}) do
    send(self(), {:navigate_after_close, path})
    closed(socket)
  end

  defp run(socket, %Entry{action: {:event, feature, name}}),
    do: socket |> closed() |> push_event("#{feature}:#{name}", %{})
end
