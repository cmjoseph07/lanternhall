defmodule LanternhallWeb.E2E.Platform.ContrastTest do
  use LanternhallWeb.E2ECase

  import LanternhallWeb.ConnCase, only: [put_install: 2]

  alias Lanternhall.Fixtures.Calls
  alias Lanternhall.Fixtures.Features.{Core, Integration}
  alias Lanternhall.Platform.{CallLog, Credentials, PlatformFeature}
  alias Lanternhall.Platform.Credentials.Credential
  alias Lanternhall.Repo
  alias PhoenixTest.Playwright

  @dark "lanternhall-dark"
  @light "lanternhall-light"

  @text_pairs (for base <- ~w(base-100 base-200 base-300),
                   {text, opacity} <- [{"base-content", 1}, {"base-content", 0.7}, {"primary", 1}] do
                 [text, opacity, base]
               end) ++
                for(
                  color <- ~w(primary secondary accent neutral info success warning error),
                  do: ["#{color}-content", 1, color]
                )

  @paint """
  const canvas = Object.assign(document.createElement("canvas"), { width: 1, height: 1 });
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  const paint = (color, alpha) => {
    ctx.fillStyle = "#010203";
    ctx.fillStyle = color;
    if (ctx.fillStyle === "#010203") throw new Error(`canvas cannot parse ${color}`);
    ctx.globalAlpha = alpha;
    ctx.fillRect(0, 0, 1, 1);
    return [...ctx.getImageData(0, 0, 1, 1).data.slice(0, 3)];
  };
  """

  @paint_pairs """
  ((pairs, themes) => {
    #{@paint}
    const probe = document.body.appendChild(document.createElement("div"));
    const resolve = (name) => {
      if (getComputedStyle(probe).getPropertyValue(`--color-${name}`).trim() === "") {
        throw new Error(`${probe.dataset.theme} has no --color-${name}`);
      }
      probe.style.color = `var(--color-${name})`;
      return getComputedStyle(probe).color;
    };
    const result = {};
    for (const theme of themes) {
      probe.dataset.theme = theme;
      result[theme] = pairs.map(([text, opacity, background]) => {
        const bg = paint(resolve(background), 1);
        const fg = paint(resolve(text), opacity);
        return { pair: `${text}@${opacity} on ${background}`, bg, fg };
      });
    }
    probe.remove();
    return result;
  })
  """

  test "every text color pair meets WCAG 2.2 AA contrast in both themes", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> Playwright.evaluate(
      "#{@paint_pairs}(#{JSON.encode!(@text_pairs)}, #{JSON.encode!([@dark, @light])})",
      fn by_theme ->
        failures =
          for {theme, pairs} <- by_theme,
              %{"pair" => pair, "bg" => bg, "fg" => fg} <- pairs,
              ratio = contrast(fg, bg),
              ratio < 4.5,
              do: "#{theme}: #{pair} is #{Float.round(ratio, 2)}:1"

        assert map_size(by_theme) == 2
        assert failures == []
      end
    )
  end

  @measure_page """
  (async (root) => {
    const settle = () => Promise.all(document.getAnimations().map((a) => a.finished));
    await settle();
    #{@paint}
    const ancestors = (el) => (el.parentElement ? [el.parentElement, ...ancestors(el.parentElement)] : []);
    const opacity = (el) =>
      [el, ...ancestors(el)].reduce((product, node) => product * Number(getComputedStyle(node).opacity), 1);
    const layersBelow = (el) => {
      const layers = document.elementsFromPoint(...center(el));
      const at = layers.indexOf(el);
      return at < 0 ? ancestors(el) : layers.slice(at + 1);
    };
    const flatten = (layers) => {
      let color = paint("#ffffff", 1);
      for (const node of layers.reverse()) color = paint(getComputedStyle(node).backgroundColor, opacity(node));
      return color;
    };
    const name = (el) => {
      const icon = [...el.classList].find((c) => c.startsWith("hero-"));
      if (icon) return `${icon} in ${name(el.closest("[aria-label]") || el.parentElement)}`;
      const label = el.getAttribute("aria-label") || el.textContent.trim().slice(0, 30);
      return `${el.tagName.toLowerCase()}${el.id ? "#" + el.id : ""} "${label}"`;
    };
    const visible = (el) => {
      const rect = el.getBoundingClientRect();
      return el.checkVisibility({ visibilityProperty: true }) && rect.width > 1 && rect.height > 1;
    };
    const center = (el) => {
      const rect = el.getBoundingClientRect();
      return [rect.left + rect.width / 2, rect.top + rect.height / 2];
    };
    const exempt = (el) => el.closest("[role=img], script, style, template");
    const all = [...document.querySelector(root).querySelectorAll("*")].filter(
      (el) => !exempt(el) && visible(el)
    );
    const results = [];

    for (const el of all) {
      const style = getComputedStyle(el);
      const icon = [...el.classList].some((c) => c.startsWith("hero-"));
      const ownText = [...el.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim());
      if (!icon && !ownText) continue;
      const size = parseFloat(style.fontSize);
      const large = size >= 24 || (size >= 18.66 && Number(style.fontWeight) >= 700);
      const bg = flatten(icon ? layersBelow(el) : [el, ...layersBelow(el)]);
      const fg = paint(icon ? style.backgroundColor : style.color, opacity(el));
      results.push({ what: `${icon ? "icon" : "text"} ${name(el)}`, minimum: icon || large ? 3 : 4.5, bg, fg });
    }

    const fieldsWithoutText = all.filter((el) => el.matches("input, textarea") && !el.value && !el.placeholder);
    for (const el of fieldsWithoutText) {
      const style = getComputedStyle(el);
      if (style.borderTopStyle === "none" || parseFloat(style.borderTopWidth) === 0) {
        results.push({ what: `border ${name(el)}`, problem: "shows no border" });
        continue;
      }
      const inside = flatten([el, ...layersBelow(el)]);
      const border = paint(style.borderTopColor, opacity(el));
      const outside = flatten(layersBelow(el));
      results.push({ what: `border ${name(el)} on its inside`, minimum: 3, bg: inside, fg: border });
      results.push({ what: `border ${name(el)} on its outside`, minimum: 3, bg: outside, fg: border });
    }

    const focusable = all.filter((el) => el.matches("a[href], button, input, select, textarea, [tabindex]"));
    for (const el of focusable) {
      el.focus({ focusVisible: true });
      await settle();
      const style = getComputedStyle(el);
      if (!el.matches(":focus-visible") || style.outlineStyle === "none" || parseFloat(style.outlineWidth) === 0) {
        results.push({ what: `focus ring ${name(el)}`, problem: "shows no focus ring" });
      } else {
        const rect = el.getBoundingClientRect();
        const ring = parseFloat(style.outlineOffset) + parseFloat(style.outlineWidth) / 2;
        const bg = flatten(document.elementsFromPoint(rect.right + ring, rect.top + rect.height / 2));
        const fg = paint(style.outlineColor, opacity(el));
        results.push({ what: `focus ring ${name(el)}`, minimum: 3, bg, fg });
      }
      el.blur();
    }
    await settle();
    return results;
  })
  """

  @pages [
    {"/", ~w(focus icon text)},
    {"/settings", ~w(focus icon text)},
    {"/settings/credentials", ~w(border focus icon text)},
    {"/settings/call-log", ~w(focus icon text)},
    {"/fixtures/core?flashes", ~w(focus icon text)}
  ]

  test "every rendered text, icon, empty field and focus ring meets WCAG 2.2 AA contrast in both themes",
       %{conn: conn} = context do
    put_install(context, features: [PlatformFeature, Core, Integration])
    :ok = Credentials.put("fixture_feed", "fixture-secret")
    Repo.update_all(Credential, set: [value: "no encrypted value"])
    :ok = Credentials.put("fixture_token", "fixture-secret")

    assert Enum.map(Credentials.list(), & &1.status) == [:undecryptable, :set, :missing]

    for {status, outcome} <- [
          {200, :ok},
          {500, :http_error},
          {nil, :transport_error},
          {nil, :blocked}
        ] do
      CallLog.record(%{Calls.example() | status: status, outcome: outcome}, DateTime.utc_now())
    end

    conn
    |> assert_pages_contrast(@dark)
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> choose_theme("light")
    |> assert_pages_contrast(@light)
  end

  test "the open palette's text, icon and focus ring meet WCAG 2.2 AA contrast in both themes",
       %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> assert_palette_contrast(@dark)
    |> Playwright.press("#palette-input", "ControlOrMeta+k")
    |> refute_has("#palette-dialog")
    |> choose_theme("light")
    |> assert_palette_contrast(@light)
  end

  @not_found "Failed to load resource: the server responded with a status of 404 (Not Found)"

  @tag :capture_log
  @tag browser_errors: [@not_found, @not_found]
  test "the error page's text and focus rings meet WCAG 2.2 AA contrast in both themes",
       %{conn: conn} do
    conn
    |> assert_error_page_contrast(@dark)
    |> visit(~p"/")
    |> assert_has("[data-phx-main].phx-connected")
    |> choose_theme("light")
    |> assert_error_page_contrast(@light)
  end

  defp assert_pages_contrast(conn, theme) do
    Enum.reduce(@pages, conn, fn {page, kinds}, conn ->
      conn
      |> visit(page)
      |> assert_has("[data-phx-main].phx-connected")
      |> assert_contrast(page, theme, kinds)
    end)
  end

  defp assert_palette_contrast(conn, theme) do
    conn
    |> open_palette()
    |> assert_contrast("the palette", theme, ~w(focus icon text), "#palette-dialog")
    |> Playwright.type("#palette-input", "no such entry")
    |> assert_has("#palette-empty", text: "No matches")
    |> assert_contrast("the palette with no match", theme, ~w(focus icon text), "#palette-dialog")
  end

  defp assert_error_page_contrast(conn, theme) do
    conn
    |> visit("/no-such-page")
    |> assert_has("#error-status")
    |> assert_contrast("/no-such-page", theme, ~w(focus text))
  end

  defp assert_contrast(conn, page, theme, expected_kinds, root \\ "body") do
    conn
    |> assert_has("html[data-theme=#{theme}]")
    |> Playwright.evaluate("#{@measure_page}(#{JSON.encode!(root)})", fn measured ->
      kinds = measured |> Enum.map(&(&1["what"] |> String.split(" ") |> hd())) |> Enum.uniq()

      failures =
        for entry <- measured,
            failure = contrast_failure(entry),
            do: "#{theme} #{page}: #{entry["what"]} #{failure}"

      assert Enum.sort(kinds) == expected_kinds, "#{page} measured only #{inspect(kinds)}"
      assert failures == []
    end)
  end

  defp contrast_failure(%{"problem" => problem}), do: problem

  defp contrast_failure(%{"minimum" => minimum, "bg" => bg, "fg" => fg}) do
    ratio = contrast(fg, bg)
    if ratio < minimum, do: "is #{Float.round(ratio, 2)}:1, needs #{minimum}:1"
  end

  # WCAG 2.2 contrast ratio of two sRGB colors (https://www.w3.org/TR/WCAG22/#dfn-contrast-ratio).
  defp contrast(a, b) do
    [darker, lighter] = Enum.sort([luminance(a), luminance(b)])
    (lighter + 0.05) / (darker + 0.05)
  end

  defp luminance(rgb) do
    [r, g, b] =
      for channel <- rgb do
        c = channel / 255
        if c <= 0.04045, do: c / 12.92, else: :math.pow((c + 0.055) / 1.055, 2.4)
      end

    0.2126 * r + 0.7152 * g + 0.0722 * b
  end
end
