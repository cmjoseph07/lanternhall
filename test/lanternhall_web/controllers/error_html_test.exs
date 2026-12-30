defmodule LanternhallWeb.ErrorHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.Template, only: [render_to_string: 4]

  defp page(status) do
    LanternhallWeb.ErrorHTML
    |> render_to_string("#{status}", "html", status: status, csp_nonce: "fixture-nonce")
    |> LazyHTML.from_document()
  end

  defp text(page, selector),
    do: page |> LazyHTML.query(selector) |> LazyHTML.text() |> String.trim()

  defp attribute(page, selector, name),
    do: page |> LazyHTML.query(selector) |> LazyHTML.attribute(name)

  defp count(page, selector), do: page |> LazyHTML.query(selector) |> Enum.count()

  for {status, message} <- [
        {400, "Bad Request"},
        {404, "Not Found"},
        {500, "Internal Server Error"}
      ] do
    test "#{status}.html names the status under the shell's top bar" do
      page = page(unquote(status))

      assert text(page, "head title") == "#{unquote(message)} · Lanternhall"
      assert text(page, "body > header h1") == unquote(message)
      assert text(page, "body > main #error-status") == "#{unquote(status)}"
      assert attribute(page, "body > header a[aria-label=Lanternhall]", "href") == ["/"]
      assert count(page, "body > header a[aria-label=Lanternhall] svg") == 1
      assert attribute(page, "body > main a#error-home", "href") == ["/"]
    end
  end

  test "takes the app's stylesheet, and the theme script under the request's nonce" do
    page = page(404)

    assert attribute(page, "head link[rel=stylesheet]", "href") == ["/assets/css/app.css"]
    assert attribute(page, "head script", "nonce") == ["fixture-nonce"]
    assert attribute(page, "head meta[name=theme-color]", "content") == [""]
  end

  test "loads no other script, and has no form token, nav or theme toggle" do
    page = page(404)

    assert count(page, "script") == 1
    assert count(page, "script[src]") == 0
    assert count(page, "meta[name=csrf-token]") == 0
    assert count(page, "nav") == 0
    assert count(page, "#theme-toggle") == 0
    assert count(page, "[phx-hook]") == 0
  end
end
