defmodule LanternhallWeb.Platform.Settings.CallLogLive do
  use LanternhallWeb, :live_view

  alias Lanternhall.Platform.{CallLog, Config}
  alias Phoenix.HTML.Form

  @row_limit 200

  @outcome_labels %{
    ok: "OK",
    http_error: "HTTP error",
    transport_error: "Transport error",
    blocked: "Blocked"
  }

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(page_title: "Call log", time_zone: Config.get().time_zone, row_limit: @row_limit)
     |> stream_configure(:entries, dom_id: &"call-#{&1.id}")}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    filter = filter(params)
    entries = CallLog.list(filter, @row_limit)

    {:noreply,
     socket
     |> assign(
       filter: filter,
       form: to_form(%{"host" => filter[:host] || "", "outcome" => filter[:outcome] || ""}),
       hosts: Enum.sort(Enum.uniq(List.wrap(filter[:host]) ++ CallLog.hosts())),
       empty?: entries == [],
       full?: length(entries) == @row_limit
     )
     |> stream(:entries, entries, reset: true)}
  end

  @impl true
  def handle_event("filter", params, socket) do
    case filter(params) do
      filter when filter == socket.assigns.filter -> {:noreply, socket}
      filter -> {:noreply, push_patch(socket, to: ~p"/settings/call-log?#{filter}")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      socket={@socket}
      flash={@flash}
      title={@page_title}
      current_path={@current_path}
      wide
    >
      <p class="text-sm text-base-content/70">
        Every outbound call of the last 30 days, newest first.
      </p>

      <.filters form={@form} hosts={@hosts} />

      <div :if={@empty?} id="call-log-empty" class="rounded-box bg-base-200 p-6 text-center text-sm">
        <p :if={@filter == []}>No outbound calls in the last 30 days.</p>
        <p :if={@filter != []}>No call passes these filters.</p>
        <.link
          :if={@filter != []}
          id="call-log-clear"
          patch={~p"/settings/call-log"}
          class="mt-2 inline-block rounded-field text-primary underline underline-offset-2 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"
        >
          Clear the filters
        </.link>
      </div>

      <div :if={not @empty?} class="rounded-box bg-base-200 px-4 py-2">
        <table id="call-log" class="w-full text-left text-sm">
          <thead class="text-xs text-base-content/70">
            <tr>
              <th scope="col" class="py-2 pe-4 font-medium">Time</th>
              <th scope="col" class="py-2 pe-4 font-medium">Call</th>
              <th scope="col" class="py-2 pe-4 font-medium">Outcome</th>
              <th scope="col" class="py-2 pe-4 text-right font-medium">Took</th>
              <th scope="col" class="py-2 pe-4 text-right font-medium">Sent</th>
              <th scope="col" class="py-2 text-right font-medium">Received</th>
            </tr>
          </thead>
          <tbody id="call-log-rows" phx-update="stream">
            <tr
              :for={{id, entry} <- @streams.entries}
              id={id}
              class="border-t border-base-300 align-top"
            >
              <td class="py-2 pe-4 font-mono text-xs leading-5 whitespace-nowrap">
                <time datetime={DateTime.to_iso8601(entry.inserted_at)}>
                  {local_time(entry.inserted_at, @time_zone)}
                </time>
              </td>
              <td class="py-2 pe-4">
                <div class="font-mono text-xs leading-5 break-all">
                  <span class="text-base-content/70">{entry.method}</span>
                  <span>{entry.host}</span><span class="text-base-content/70">{entry.path}</span>
                </div>
                <div class="text-xs text-base-content/70">
                  {entry.feature}<span :if={entry.origin}> · {entry.origin}</span>
                </div>
              </td>
              <td class="py-2 pe-4 font-mono text-xs leading-5 whitespace-nowrap">
                <.status entry={entry} />
              </td>
              <td class="py-2 pe-4 text-right font-mono text-xs leading-5 whitespace-nowrap">
                {entry.duration_ms} ms
              </td>
              <td class="py-2 pe-4 text-right font-mono text-xs leading-5 whitespace-nowrap">
                {bytes(entry.request_bytes)}
              </td>
              <td class="py-2 text-right font-mono text-xs leading-5 whitespace-nowrap">
                {bytes(entry.response_bytes)}
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <p :if={@full?} id="call-log-limit" class="text-xs text-base-content/70">
        Showing the newest {@row_limit} calls.
      </p>
    </Layouts.app>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true
  attr :hosts, :list, required: true

  defp filters(assigns) do
    ~H"""
    <.form
      for={@form}
      id="call-log-filter"
      phx-change="filter"
      phx-hook=".FiltersFromUrl"
      data-host={@form[:host].value}
      data-outcome={@form[:outcome].value}
      class="flex flex-wrap gap-4"
    >
      <.filter_select id="call-log-filter-host" label="Host" field={@form[:host]}>
        {Form.options_for_select([{"All hosts", ""} | @hosts], @form[:host].value)}
      </.filter_select>
      <.filter_select id="call-log-filter-outcome" label="Outcome" field={@form[:outcome]}>
        {Form.options_for_select([{"All outcomes", ""} | outcome_options()], @form[:outcome].value)}
      </.filter_select>
    </.form>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".FiltersFromUrl">
      export default {
        updated() {
          for (const field of this.el.querySelectorAll("select")) {
            field.value = this.el.dataset[field.name]
          }
        },
      }
    </script>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :field, Phoenix.HTML.FormField, required: true
  slot :inner_block, required: true

  defp filter_select(assigns) do
    ~H"""
    <label for={@id} class="flex items-center gap-2 text-sm">
      <span class="text-base-content/70">{@label}</span>
      <select
        id={@id}
        name={@field.name}
        class="rounded-field border border-base-content/20 bg-base-200 py-1.5 ps-2 pe-8 text-sm focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"
      >
        {render_slot(@inner_block)}
      </select>
    </label>
    """
  end

  attr :entry, CallLog.Entry, required: true

  defp status(assigns) do
    ~H"""
    <span
      data-outcome={@entry.outcome}
      class={[
        "inline-block rounded-selector px-1.5",
        @entry.status == nil && "font-sans",
        @entry.outcome == :blocked && "bg-warning font-medium text-warning-content",
        @entry.outcome in [:http_error, :transport_error] &&
          "bg-error font-medium text-error-content"
      ]}
    >
      {@entry.status || outcome_label(@entry.outcome)}
    </span>
    """
  end

  defp filter(params) do
    Enum.reject(
      [host: host(params["host"]), outcome: outcome(params["outcome"])],
      fn {_field, value} -> is_nil(value) end
    )
  end

  defp host(host) when is_binary(host) and host != "", do: host
  defp host(_host), do: nil

  defp outcome(name), do: Enum.find(CallLog.outcomes(), &(Atom.to_string(&1) == name))

  defp outcome_options,
    do: for(outcome <- CallLog.outcomes(), do: {outcome_label(outcome), outcome})

  defp outcome_label(outcome), do: Map.fetch!(@outcome_labels, outcome)

  defp local_time(%DateTime{} = time, time_zone) do
    time |> DateTime.shift_zone!(time_zone) |> Calendar.strftime("%Y-%m-%d %H:%M:%S")
  end

  defp bytes(count) when count < 1_000, do: "#{count} B"
  defp bytes(count) when count < 999_950, do: "#{Float.round(count / 1_000, 1)} kB"
  defp bytes(count), do: "#{Float.round(count / 1_000_000, 1)} MB"
end
