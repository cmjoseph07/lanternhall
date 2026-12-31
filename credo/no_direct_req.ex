defmodule Lanternhall.Credo.NoDirectReq do
  @moduledoc false

  use Credo.Check, base_priority: :high, category: :warning

  @senders [[:Req], [:Req, :Request]]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    ctx = Context.build(source_file, params, __MODULE__)
    result = Credo.Code.prewalk(source_file, &walk/2, ctx)
    result.issues
  end

  defp walk({:__aliases__, meta, module} = ast, ctx) when module in @senders do
    {ast, put_issue(ctx, issue_for(ctx, meta, Enum.join(module, ".")))}
  end

  defp walk(ast, ctx), do: {ast, ctx}

  defp issue_for(ctx, meta, trigger) do
    format_issue(
      ctx,
      message:
        "Call Lanternhall.Platform.HTTP.request/2 in place of #{trigger}: " <>
          "it checks the allowlist and writes the call log.",
      trigger: trigger,
      line_no: meta[:line],
      column: meta[:column]
    )
  end
end
