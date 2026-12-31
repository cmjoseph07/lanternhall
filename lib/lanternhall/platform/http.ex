defmodule Lanternhall.Platform.HTTP do
  @moduledoc false

  alias Lanternhall.Platform.{CallLog, Feature, Features}
  alias Lanternhall.Platform.HTTP.DisallowedHost

  @always_hidden_headers ["authorization", "cookie"]

  @type option ::
          {:sensitive_path, boolean()} | {:sensitive_headers, [String.t()]} | {atom(), term()}

  @typep call :: %{feature: String.t(), origin: String.t() | nil, sensitive_path?: boolean()}
  @typep hidden_headers :: [{String.t(), String.t()}]

  @spec request(Feature.id(), [option()]) :: {:ok, Req.Response.t()} | {:error, Exception.t()}
  def request(feature, options) do
    {sensitive_path?, options} = Keyword.pop(options, :sensitive_path, false)
    {sensitive_headers, options} = Keyword.pop(options, :sensitive_headers, [])

    call = %{
      feature: Atom.to_string(feature),
      origin: Logger.metadata()[:origin],
      sensitive_path?: sensitive_path?
    }

    {request, hidden} =
      :lanternhall
      |> Application.get_env(__MODULE__, [])
      |> Keyword.merge(options)
      |> Keyword.put(:redirect, false)
      |> Req.new()
      |> take_headers(@always_hidden_headers ++ sensitive_headers)

    request
    |> Req.Request.append_request_steps(
      refuse_disallowed_host: &refuse_disallowed_host(&1, call),
      start_attempt: &start_attempt(&1, hidden)
    )
    |> Req.Request.prepend_response_steps(record_attempt: &record_attempt(&1, call, hidden))
    |> Req.Request.prepend_error_steps(record_attempt: &record_attempt(&1, call, hidden))
    |> Req.request()
  end

  @spec take_headers(Req.Request.t(), [String.t()]) :: {Req.Request.t(), hidden_headers()}
  defp take_headers(request, names) do
    hidden = for name <- names, value <- Req.Request.get_header(request, name), do: {name, value}

    {Enum.reduce(names, request, &Req.Request.delete_header(&2, &1)), hidden}
  end

  @spec refuse_disallowed_host(Req.Request.t(), call()) ::
          Req.Request.t() | {Req.Request.t(), DisallowedHost.t()}
  defp refuse_disallowed_host(request, call) do
    if allowed?(request.url) do
      request
    else
      record(request, call, %{
        status: nil,
        outcome: :blocked,
        duration_ms: 0,
        request_bytes: 0,
        response_bytes: 0
      })

      Req.Request.halt(request, %DisallowedHost{host: authority(request.url)})
    end
  end

  defp allowed?(%URI{scheme: scheme, host: host} = url) do
    (scheme == "https" or (scheme == "http" and host == "localhost")) and
      authority(url) in Features.allowed_hosts()
  end

  defp authority(%URI{host: host, port: port}) do
    host = String.downcase(host || "")

    if port == 443, do: host, else: "#{host}:#{port}"
  end

  @spec start_attempt(Req.Request.t(), hidden_headers()) :: Req.Request.t()
  defp start_attempt(request, hidden) do
    request
    |> Req.Request.put_headers(hidden)
    |> Req.Request.put_private(:lanternhall_attempt, %{
      started_at: System.monotonic_time(:millisecond),
      request_bytes: body_bytes(request.body)
    })
  end

  @spec record_attempt({Req.Request.t(), result}, call(), hidden_headers()) ::
          {Req.Request.t(), result}
        when result: Req.Response.t() | Exception.t()
  defp record_attempt({request, result}, call, hidden) do
    case Req.Request.get_private(request, :lanternhall_attempt) do
      nil ->
        {request, result}

      attempt ->
        record(
          request,
          call,
          Map.merge(outcome(result), %{
            duration_ms: System.monotonic_time(:millisecond) - attempt.started_at,
            request_bytes: attempt.request_bytes
          })
        )

        {end_attempt(request, hidden), result}
    end
  end

  @spec end_attempt(Req.Request.t(), hidden_headers()) :: Req.Request.t()
  defp end_attempt(request, hidden) do
    hidden
    |> Enum.reduce(request, fn {name, _value}, request ->
      Req.Request.delete_header(request, name)
    end)
    |> Req.Request.put_private(:lanternhall_attempt, nil)
  end

  defp outcome(%Req.Response{status: status, body: body}) do
    %{
      status: status,
      outcome: if(status < 400, do: :ok, else: :http_error),
      response_bytes: body_bytes(body)
    }
  end

  defp outcome(%{__exception__: true}) do
    %{status: nil, outcome: :transport_error, response_bytes: 0}
  end

  defp record(request, call, outcome) do
    _entry =
      CallLog.record(
        Map.merge(outcome, %{
          feature: call.feature,
          origin: call.origin,
          method: request.method |> to_string() |> String.upcase(),
          host: authority(request.url),
          path: if(call.sensitive_path?, do: "[redacted]", else: request.url.path || "/")
        }),
        DateTime.utc_now()
      )

    :ok
  end

  defp body_bytes(nil), do: 0
  defp body_bytes(body) when is_binary(body) or is_list(body), do: IO.iodata_length(body)
end
