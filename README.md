# Lanternhall

Lanternhall is a web dashboard for planning your day, week, month, quarter and year.
It is made for one person: it runs on your own computer, answers only there, and has no login.

Status: early.
The platform is in place; the planning modules and an installer are not built yet.

## Run it

You need macOS or Linux, and [mise](https://mise.jdx.dev/getting-started.html) active in your shell.
mise installs the pinned version of every other tool.

```sh
mise install     # Erlang, Elixir, Node, pnpm and the check tools
mix setup        # dependencies, database, assets
mix phx.server
```

Then open <http://localhost:4000>.

## Configure it

An install reads one config file, which sets its kind (personal or work) and the optional modules it runs.
`config/install/` holds a commented example of each kind.
In development the server uses the personal one.
To use another file, name it in `LANTERNHALL_CONFIG`:

```sh
LANTERNHALL_CONFIG=config/install/work.example.exs mix phx.server
```

Check a file of your own without starting the app:

```sh
mix lanternhall.config.check path/to/config.exs
```

## Check a change

Once, install the JavaScript tools and the test browser:

```sh
pnpm --dir assets install
pnpm --dir assets exec playwright install --with-deps chromium
```

Then run both checks:

```sh
mix precommit    # format, compile, lint, security scan, unit tests
mix e2e          # the app in Chromium
```
