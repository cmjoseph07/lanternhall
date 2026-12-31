defmodule Lanternhall.Platform.Palette do
  @moduledoc false

  alias Lanternhall.Platform.Features
  alias Lanternhall.Platform.Palette.Entry

  @max_results 20

  @starts_text 0
  @starts_word 1
  @in_order 2

  @spec index() :: [Entry.t()]
  def index do
    pages =
      for page <- Features.nav_pages() do
        %Entry{id: page.path, label: page.label, group: "Pages", action: {:navigate, page.path}}
      end

    pages ++ Features.palette_entries()
  end

  @spec search([Entry.t()], String.t()) :: [Entry.t()]
  def search(index, query) do
    case query |> String.trim() |> String.downcase() do
      "" -> Enum.take(index, @max_results)
      needle -> index |> ranked(needle) |> Enum.take(@max_results)
    end
  end

  defp ranked(index, needle) do
    matches = for entry <- index, rank = rank(entry, needle), do: {rank, entry}

    matches
    |> Enum.sort_by(fn {rank, entry} -> {rank, String.length(entry.label)} end)
    |> Enum.map(fn {_rank, entry} -> entry end)
  end

  defp rank(%Entry{label: label, keywords: keywords}, needle) do
    [label | keywords]
    |> Enum.map(&text_rank(String.downcase(&1), needle))
    |> Enum.reject(&is_nil/1)
    |> Enum.min(fn -> nil end)
  end

  defp text_rank(text, needle) do
    cond do
      String.starts_with?(text, needle) -> @starts_text
      word_starts_with?(text, needle, false) -> @starts_word
      in_order?(text, needle) -> @in_order
      true -> nil
    end
  end

  defp word_starts_with?(<<char::utf8, rest::binary>> = text, needle, inside_word?) do
    (not inside_word? and String.starts_with?(text, needle)) or
      word_starts_with?(rest, needle, word_char?(char))
  end

  defp word_starts_with?(_text, _needle, _inside_word?), do: false

  defp word_char?(char), do: char in ?a..?z or char in ?0..?9 or char > 127

  defp in_order?(_text, ""), do: true

  defp in_order?(<<char::utf8, text::binary>>, <<char::utf8, needle::binary>>),
    do: in_order?(text, needle)

  defp in_order?(<<_char::utf8, text::binary>>, needle), do: in_order?(text, needle)
  defp in_order?(_text, _needle), do: false
end
