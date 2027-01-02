defmodule Lanternhall.Platform.PaletteTest do
  use ExUnit.Case, async: true

  alias Lanternhall.Platform.Palette
  alias Lanternhall.Platform.Palette.Entry

  defp entry(label, keywords \\ []) do
    %Entry{
      id: label,
      label: label,
      group: "Fixtures",
      keywords: keywords,
      action: {:navigate, "/"}
    }
  end

  defp labels(entries), do: Enum.map(entries, & &1.label)

  defp found(index, dynamic \\ [], query) do
    index |> Enum.map(&entry/1) |> Palette.search(Enum.map(dynamic, &entry/1), query) |> labels()
  end

  describe "index/0" do
    test "holds the enabled features' pages in nav order, then their entries in registry order" do
      assert Enum.map(Palette.index(), &{&1.group, &1.label, &1.action}) == [
               {"Pages", "Landing", {:navigate, "/"}},
               {"Pages", "Fixture core", {:navigate, "/fixtures/core"}},
               {"Pages", "Settings", {:navigate, "/settings"}},
               {"Settings", "Credentials", {:navigate, "/settings/credentials"}},
               {"Settings", "Call log", {:navigate, "/settings/call-log"}},
               {"Theme", "Theme: dark", {:event, :platform, "theme-dark"}},
               {"Theme", "Theme: light", {:event, :platform, "theme-light"}},
               {"Theme", "Theme: system", {:event, :platform, "theme-system"}},
               {"Fixtures", "Fixture fields", {:navigate, "/fixtures/core/fields"}}
             ]
    end

    test "holds no page and no entry of a feature the install leaves disabled" do
      labels = Enum.map(Palette.index(), & &1.label)

      refute "Fixture personal" in labels
      refute "Fixture greeting" in labels
    end
  end

  describe "search/3 matching" do
    test "finds the labels that hold the query's letters in order, with gaps" do
      assert found(["Settings", "Landing"], "stg") == ["Settings"]
      assert found(["Settings", "Landing"], "ldg") == ["Landing"]
    end

    test "finds nothing when the letters are there in another order" do
      assert found(["Settings"], "gts") == []
    end

    test "ignores case in the query and in the label" do
      assert found(["Settings"], "SETT") == ["Settings"]
      assert found(["CALL LOG"], "call") == ["CALL LOG"]
    end

    test "matches letters outside ASCII, whatever their case" do
      assert found(["École"], "éco") == ["École"]
    end

    test "matches whole letters, never some of the bytes of two letters" do
      assert found(["Ã©"], "é") == []
    end

    test "ignores spaces around the query" do
      assert found(["Settings", "Landing"], "  sett ") == ["Settings"]
    end

    test "matches a keyword as it matches the label" do
      index = [entry("Settings", ["preferences"]), entry("Landing")]

      assert index |> Palette.search([], "pref") |> labels() == ["Settings"]
    end
  end

  describe "search/3 ranking" do
    test "puts a label that starts with the query first, then one with a word that starts with it, then any other match" do
      assert found(["Reset", "A set", "Settings"], "set") == ["Settings", "A set", "Reset"]
    end

    test "ranks an entry by the best match among its label and its keywords" do
      index = [entry("Reset"), entry("Resets", ["settings"])]

      assert index |> Palette.search([], "set") |> labels() == ["Resets", "Reset"]
    end

    test "starts a word after any character that is no letter and no digit" do
      assert found(["Old ark", "Theme:dark"], "dark") == ["Theme:dark", "Old ark"]
    end

    test "takes a digit for part of a word" do
      assert found(["V2beta", "Abeta"], "beta") == ["Abeta", "V2beta"]
    end

    test "takes a letter outside ASCII for part of a word" do
      assert found(["Écoles", "Acole"], "cole") == ["Acole", "Écoles"]
    end

    test "matches a query of several words where a word starts" do
      assert found(["Score com", "Fixture core command"], "core com") ==
               ["Fixture core command", "Score com"]
    end

    test "puts the shortest label first among equal matches" do
      assert found(["Settings sync", "Settings"], "set") == ["Settings", "Settings sync"]
    end

    test "keeps the index order among equal matches of one length" do
      assert found(["Setb", "Seta"], "set") == ["Setb", "Seta"]
    end
  end

  describe "search/3 limit" do
    test "returns the first 20 entries of the index for an empty query" do
      labels = Enum.map(1..25, &"Entry #{&1}")

      assert found(labels, "") == Enum.take(labels, 20)
      assert found(labels, "   ") == Enum.take(labels, 20)
    end

    test "returns the 20 best matches, wherever the index holds them" do
      labels = Enum.map(1..24, &"Reset #{&1}") ++ ["Settings"]

      results = found(labels, "set")

      assert length(results) == 20
      assert hd(results) == "Settings"
    end
  end

  describe "search/3 with dynamic entries" do
    test "ranks them with the index: start of the text, start of a word, any other match" do
      assert found(["Closet key", "Old settings"], ["A set", "Settings", "Asset"], "set") ==
               ["Settings", "A set", "Old settings", "Asset", "Closet key"]
    end

    test "puts the entry of the index first among equal matches of one length" do
      assert found(["Setb"], ["Seta"], "set") == ["Setb", "Seta"]
    end

    test "lists none of them for an empty query" do
      assert found(["Settings"], ["Setup"], "") == ["Settings"]
      assert found(["Settings"], ["Setup"], "   ") == ["Settings"]
    end

    test "returns the 20 best matches of both" do
      results = found(Enum.map(1..12, &"Reset #{&1}"), Enum.map(1..12, &"Set #{&1}"), "set")

      assert results == Enum.map(1..12, &"Set #{&1}") ++ Enum.map(1..8, &"Reset #{&1}")
    end
  end

  describe "dynamic/1" do
    test "holds the entries the enabled features find for the query" do
      assert "la" |> Palette.dynamic() |> Enum.map(&{&1.group, &1.label, &1.action}) == [
               {"Fixture finds", "Lab", {:navigate, "/fixtures/core/fields"}},
               {"Fixture finds", "Lantern", {:navigate, "/fixtures/core/fields"}},
               {"Fixture finds", "Oak lab", {:navigate, "/fixtures/core/fields"}},
               {"Fixture finds", "Flagpole", {:navigate, "/fixtures/core/fields"}}
             ]
    end

    test "asks for the query without the spaces around it and in lower case" do
      assert "  OAK " |> Palette.dynamic() |> labels() == ["Oak lab"]
    end

    test "asks no feature for an empty query" do
      assert Palette.dynamic("") == []
      assert Palette.dynamic("   ") == []
    end
  end
end
