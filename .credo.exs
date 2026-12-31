%{
  configs: [
    %{
      name: "default",
      files: %{included: ["credo/", "lib/", "test/"]},
      requires: ["credo/no_direct_req.ex"],
      strict: true,
      checks: %{
        extra: [
          {Credo.Check.Warning.ForbiddenModule,
           [
             files: %{excluded: [".credo.exs", "config/"]},
             modules: [{Jason, "Use Elixir's JSON instead of Jason."}]
           ]},
          {Lanternhall.Credo.NoDirectReq,
           [files: %{excluded: ["lib/lanternhall/platform/http.ex"]}]}
        ]
      }
    }
  ]
}
