defmodule Lanternhall.DataLayerTest do
  use Lanternhall.DataCase

  alias Lanternhall.Platform.CallLog.Entry

  @other_datetime_types [:utc_datetime, :naive_datetime, :naive_datetime_usec]
  @tables_of_a_library ["oban_jobs", "schema_migrations"]

  test "every datetime field of every schema is :utc_datetime_usec" do
    {:ok, modules} = :application.get_key(:lanternhall, :modules)
    schemas = Enum.filter(modules, &schema?/1)

    other =
      for schema <- schemas,
          field <- schema.__schema__(:fields),
          type = schema.__schema__(:type, field),
          type in @other_datetime_types,
          do: {schema, field, type}

    assert Entry in schemas
    assert other == []
  end

  test "every table is STRICT, but for the tables that a library creates" do
    %{rows: rows} =
      Repo.query!("""
      SELECT name FROM pragma_table_list
      WHERE schema = 'main' AND type = 'table' AND strict = 0 AND name NOT LIKE 'sqlite_%'
      ORDER BY name
      """)

    assert List.flatten(rows) == @tables_of_a_library
  end

  defp schema?(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :__schema__, 1)
  end
end
