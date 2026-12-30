defmodule LanternhallWeb.ErrorHTML do
  use LanternhallWeb, :html

  def render(template, assigns) do
    page(%{
      status: assigns.status,
      message: Phoenix.Controller.status_message_from_template(template),
      nonce: assigns.csp_nonce
    })
  end

  defp page(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <Layouts.head_tags page_title={@message} nonce={@nonce} />
      </head>
      <body>
        <Layouts.top_bar title={@message} />
        <main class="space-y-4 p-6">
          <p id="error-status" class="text-6xl font-semibold text-base-content/70 tabular-nums">
            {@status}
          </p>
          <.link id="error-home" href={~p"/"} class="link link-primary">Back to Landing</.link>
        </main>
      </body>
    </html>
    """
  end
end
