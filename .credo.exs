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
           ]}
        ]
      }
    }
  ]
}
