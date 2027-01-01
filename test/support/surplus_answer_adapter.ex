defmodule Lanternhall.SurplusAnswerAdapter do
  @moduledoc false

  def run(request) do
    {request,
     %Req.HTTPError{protocol: :http1, reason: {:unexpected_data, "s3cret-past-content-length"}}}
  end
end
