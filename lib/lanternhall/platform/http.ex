defmodule Lanternhall.Platform.HTTP do
  @moduledoc false

  alias Lanternhall.Platform.{CallLog, Feature, Features}
  alias Lanternhall.Platform.HTTP.DisallowedHost

  @req_options [:method, :url, :base_url, :params, :headers, :auth, :body, :json]
  @always_hidden_headers ["authorization", "cookie"]

  @type option ::
          {:method, atom() | String.t()}
          | {:url, String.t() | URI.t()}
          | {:base_url, String.t() | URI.t()}
          | {:params, Enumerable.t()}
          | {:headers, Enumerable.t()}
          | {:auth, String.t() | {:basic | :bearer | :digest, String.t()}}
          | {:body, iodata()}
          | {:json, term()}
          | {:sensitive_path, boolean()}
          | {:sensitive_headers, [String.t() | atom()]}

  @typep call :: %{feature: String.t(), origin: String.t() | nil, sensitive_path?: boolean()}
  @typep headers :: %{optional(String.t()) => [String.t()]}
  @typep hidden_names :: MapSet.t(String.t())

  @spec request(Feature.id(), [option()]) :: {:ok, Req.Response.t()} | {:error, Exception.t()}
  def request(feature, options) do
    {sensitive_path?, options} = Keyword.pop(options, :sensitive_path, false)
    {sensitive_headers, options} = Keyword.pop(options, :sensitive_headers, [])
    hidden_names = MapSet.new(@always_hidden_headers ++ sensitive_headers, &spelling/1)

    call = %{
      feature: Atom.to_string(feature),
      origin: Logger.metadata()[:origin],
      sensitive_path?: sensitive_path?
    }

    {request, hidden} =
      options
      |> refuse_other_options()
      |> Keyword.merge(redirect: false, retry: false)
      |> Keyword.merge(Application.get_env(:lanternhall, __MODULE__, []))
      |> Req.new()
      |> Map.update!(:method, &(&1 |> to_string() |> String.upcase()))
      |> take_headers(hidden_names)

    request
    |> Req.Request.append_request_steps(
      refuse_disallowed_host: &refuse_disallowed_host(&1, call),
      start_attempt: &start_attempt(&1, hidden)
    )
    |> Req.Request.prepend_response_steps(record_attempt: &record_attempt(&1, call, hidden_names))
    |> Req.Request.prepend_error_steps(
      record_attempt: &record_attempt(&1, call, hidden_names),
      strip_data: fn {request, error} -> {request, without_data(error)} end
    )
    |> Req.request()
  rescue
    Jason.EncodeError ->
      {:error, %RuntimeError{message: "encoding the request body as JSON failed"}}
  end

  @spec refuse_other_options([option()]) :: [option()]
  defp refuse_other_options(options) do
    case Keyword.drop(options, @req_options) do
      [] ->
        options

      others ->
        raise ArgumentError,
              "#{inspect(__MODULE__)} takes no option #{inspect(Keyword.keys(others))}"
    end
  end

  @spec take_headers(Req.Request.t(), hidden_names()) :: {Req.Request.t(), headers()}
  defp take_headers(request, hidden_names) do
    {hidden, shown} =
      Map.split_with(request.headers, fn {name, _values} -> spelling(name) in hidden_names end)

    {%{request | headers: shown}, hidden}
  end

  defp spelling(name) do
    name |> to_string() |> String.downcase(:ascii) |> String.replace("_", "-")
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
    host = (host || "") |> String.replace_invalid() |> String.downcase(:ascii)

    if port == 443 and host != "", do: host, else: "#{host}:#{port}"
  end

  @spec start_attempt(Req.Request.t(), headers()) :: Req.Request.t()
  defp start_attempt(request, hidden) do
    request
    |> Map.update!(:headers, &Map.merge(&1, hidden))
    |> Req.Request.put_private(:lanternhall_attempt, %{
      started_at: System.monotonic_time(:millisecond),
      request_bytes: body_bytes(request.body)
    })
  end

  @spec record_attempt({Req.Request.t(), result}, call(), hidden_names()) ::
          {Req.Request.t(), result}
        when result: Req.Response.t() | Exception.t()
  defp record_attempt({request, result}, call, hidden_names) do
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

        {end_attempt(request, hidden_names), result}
    end
  end

  @spec end_attempt(Req.Request.t(), hidden_names()) :: Req.Request.t()
  defp end_attempt(request, hidden_names) do
    {request, _sent} = take_headers(request, hidden_names)

    Req.Request.put_private(request, :lanternhall_attempt, nil)
  end

  defp without_data(%Req.HTTPError{reason: reason} = error) when is_tuple(reason),
    do: %{error | reason: elem(reason, 0)}

  defp without_data(%Jason.DecodeError{position: position}),
    do: %RuntimeError{message: "decoding response body failed at byte #{position}"}

  defp without_data(error), do: error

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
          method: request.method,
          host: authority(request.url),
          path: if(call.sensitive_path?, do: "[redacted]", else: request.url.path || "/")
        }),
        DateTime.utc_now()
      )

    :ok
  end

  defp body_bytes(nil), do: 0
  defp body_bytes(body) when is_binary(body) or is_list(body), do: IO.iodata_length(body)
  defp body_bytes(_stream), do: raise(ArgumentError, "a body is sent whole, not as a stream")
end
