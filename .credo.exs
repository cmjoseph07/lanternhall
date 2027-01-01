%{
  configs: [
    %{
      name: "default",
      files: %{included: ["lib/", "test/"]},
      strict: true,
      checks: %{
        extra: [
          {Credo.Check.Warning.ForbiddenModule,
           [
             files: %{excluded: [".credo.exs", "config/"]},
             modules: [{Jason, "Use Elixir's JSON instead of Jason."}]
           ]},
          {Credo.Check.Warning.ForbiddenModule,
           [
             files: %{excluded: [".credo.exs", "lib/lanternhall/platform/http.ex"]},
             modules: [
               {Req,
                "Call Lanternhall.Platform.HTTP.request/2 in place of Req: it checks the allowlist and writes the call log."},
               {Req.Request,
                "Call Lanternhall.Platform.HTTP.request/2 in place of Req.Request: it checks the allowlist and writes the call log."}
             ]
           ]}
        ]
      }
    }
  ]
}
