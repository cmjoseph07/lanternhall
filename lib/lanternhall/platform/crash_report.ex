defmodule Lanternhall.Platform.CrashReport do
  @moduledoc false
  @behaviour Logger.Translator

  @filtered "[FILTERED]"

  @impl true
  def translate(min_level, level, :report, {label, %{reason: _reason} = report})
      when not is_struct(report) do
    report = Map.new(report, &without_data/1)
    Logger.Translator.translate(min_level, level, :report, {label, report})
  end

  def translate(_min_level, _level, _kind, _message), do: :none

  defp without_data({:reason, {reason, [_ | _] = stacktrace}}),
    do: {:reason, {reason, Plug.Crypto.prune_args_from_stacktrace(stacktrace)}}

  defp without_data({key, _data}) when key in [:args, :last_message, :state],
    do: {key, @filtered}

  defp without_data(field), do: field
end
