defmodule Lanternhall.Application do
  @moduledoc false

  use Application

  alias Lanternhall.Platform.{Config, CrashReport, Features, Uptime}

  @impl true
  def start(_type, _args) do
    Uptime.mark_started()
    :ok = Logger.add_translator({CrashReport, :translate})

    config = Config.take_from_app_env()

    children =
      [
        Lanternhall.Repo,
        {Ecto.Migrator,
         repos: Application.fetch_env!(:lanternhall, :ecto_repos), skip: skip_migrations?()},
        {Phoenix.PubSub, name: Lanternhall.PubSub},
        {Oban, oban_options(config)}
      ] ++
        Features.children(config) ++
        [
          LanternhallWeb.Endpoint
        ]

    opts = [strategy: :one_for_one, name: Lanternhall.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp oban_options(config) do
    :lanternhall
    |> Application.fetch_env!(Oban)
    |> Keyword.put(:cron, crontab: Features.cron(config), timezone: config.time_zone)
  end

  defp skip_migrations? do
    System.get_env("RELEASE_NAME") == nil
  end
end
