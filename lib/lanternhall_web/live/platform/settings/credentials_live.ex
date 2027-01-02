defmodule LanternhallWeb.Platform.Settings.CredentialsLive do
  use LanternhallWeb, :live_view

  alias Lanternhall.Platform.{Config, Credentials}

  @status_labels %{set: "Set", missing: "Missing", undecryptable: "Needs re-entry"}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: :ok = Credentials.subscribe()

    {:ok,
     assign(socket,
       page_title: "Credentials",
       time_zone: Config.get().time_zone,
       credentials: Credentials.list()
     )}
  end

  @impl true
  def handle_event("save", %{"name" => name, "secret" => secret}, socket) do
    case Credentials.put(name, secret) do
      :ok ->
        {:noreply, socket |> clear_flash() |> push_event("credential-saved", %{name: name})}

      {:error, reason} ->
        {:noreply, refuse(socket, "Not saved: #{refusal(reason)}")}
    end
  end

  def handle_event("delete", %{"name" => name}, socket) do
    case Credentials.delete(name) do
      :ok -> {:noreply, clear_flash(socket)}
      {:error, reason} -> {:noreply, refuse(socket, "Not deleted: #{refusal(reason)}")}
    end
  end

  @impl true
  def handle_info({Credentials, _event, _name}, socket),
    do: {:noreply, assign(socket, credentials: Credentials.list())}

  def handle_info({:refused, message}, socket), do: {:noreply, put_flash(socket, :error, message)}

  defp refuse(socket, message) do
    send(self(), {:refused, message})
    clear_flash(socket)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app socket={@socket} flash={@flash} title={@page_title} current_path={@current_path}>
      <p class="text-sm text-base-content/70">
        Each value is stored encrypted, and this page never shows it again.
      </p>

      <p
        :if={@credentials == []}
        id="credentials-empty"
        class="rounded-box bg-base-200 p-6 text-center text-sm"
      >
        No enabled module needs a credential.
      </p>

      <.credential
        :for={credential <- @credentials}
        id={"credential-#{credential.name}"}
        credential={credential}
        time_zone={@time_zone}
        disabled={!connected?(@socket)}
      />
      <script :type={Phoenix.LiveView.ColocatedHook} name=".EmptyOnceSaved">
        export default {
          mounted() {
            this.handleEvent("credential-saved", ({ name }) => {
              if (name === this.el.dataset.name) this.el.reset()
            })
          },
        }
      </script>
    </Layouts.app>
    """
  end

  attr :id, :string, required: true
  attr :credential, :map, required: true
  attr :time_zone, :string, required: true
  attr :disabled, :boolean, required: true

  defp credential(assigns) do
    ~H"""
    <section
      id={@id}
      aria-labelledby={"#{@id}-label"}
      class="rounded-box bg-base-200 p-4 text-sm break-words"
    >
      <div class="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <h2 id={"#{@id}-label"} class="min-w-0 font-semibold">
          <label for={"#{@id}-secret"}>{@credential.label}</label>
        </h2>
        <div class="flex flex-wrap items-baseline gap-x-3">
          <.status credential={@credential} time_zone={@time_zone} />
          <button
            :if={@credential.status != :missing}
            id={"#{@id}-delete"}
            type="button"
            disabled={@disabled}
            aria-label={"Delete #{@credential.label}"}
            data-confirm={"Delete the value of #{@credential.label}? This cannot be undone."}
            phx-click={
              JS.push("delete", value: %{name: @credential.name}) |> JS.focus(to: "##{@id}-secret")
            }
            class="cursor-pointer rounded-field text-error underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"
          >
            Delete
          </button>
        </div>
      </div>
      <p class="font-mono text-xs leading-5 text-base-content/70">
        {@credential.name} · {@credential.feature}
      </p>
      <div id={"#{@id}-help"} class="mt-2 space-y-2">
        <p>{@credential.help}</p>
        <p :if={@credential.status == :undecryptable}>
          The stored value does not decrypt with the vault key of this install. Enter it again.
        </p>
      </div>
      <.form
        for={%{}}
        id={"#{@id}-form"}
        action={~p"/settings/credentials"}
        csrf_token={false}
        phx-submit="save"
        phx-hook=".EmptyOnceSaved"
        data-name={@credential.name}
        class="mt-3 flex items-center gap-2"
      >
        <input type="hidden" name="name" value={@credential.name} />
        <input
          id={"#{@id}-secret"}
          type="password"
          name="secret"
          required
          disabled={@disabled}
          autocomplete="one-time-code"
          aria-describedby={"#{@id}-help"}
          class="min-w-0 flex-1 rounded-field border border-base-content/50 bg-base-100 px-2 py-1.5 font-mono focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"
        />
        <button
          type="submit"
          disabled={@disabled}
          aria-label={"Save #{@credential.label}"}
          class="cursor-pointer rounded-field border border-base-content/20 bg-base-100 px-3 py-1.5 font-medium hover:bg-base-300 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary motion-safe:transition-colors"
        >
          Save
        </button>
      </.form>
    </section>
    """
  end

  attr :credential, :map, required: true
  attr :time_zone, :string, required: true

  defp status(assigns) do
    ~H"""
    <p role="status" class="flex flex-wrap items-baseline gap-x-3">
      <span
        data-status={@credential.status}
        class={[
          @credential.status != :set && "rounded-selector px-1.5 font-medium",
          @credential.status == :missing && "bg-warning text-warning-content",
          @credential.status == :undecryptable && "bg-error text-error-content"
        ]}
      >
        {status_label(@credential.status)}
      </span>
      <span :if={@credential.updated_at} class="text-xs text-base-content/70">
        Saved <.local_time at={@credential.updated_at} time_zone={@time_zone} />
      </span>
    </p>
    """
  end

  defp status_label(status), do: Map.fetch!(@status_labels, status)

  defp refusal(:blank), do: "the value is empty."
  defp refusal(:undeclared), do: "no enabled module needs this credential."
  defp refusal(:refused_by_database), do: "the database refused it. Try again."
end
