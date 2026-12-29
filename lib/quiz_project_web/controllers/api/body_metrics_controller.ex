defmodule QuizProjectWeb.Api.BodyMetricsController do
  use QuizProjectWeb, :controller

  alias QuizProject.BodyMetrics
  alias QuizProjectWeb.Api.{Response, Serializer}

  @doc "Medições da conta; `from` e `to` (AAAA-MM-DD) limitam o intervalo."
  def index(conn, params) do
    with {:ok, from} <- date(params["from"]),
         {:ok, to} <- date(params["to"]) do
      list = BodyMetrics.list_measurements(conn.assigns.current_user, from: from, to: to)
      Response.ok(conn, Enum.map(list, &Serializer.body_measurement/1))
    else
      :error -> Response.validation(conn, ["from e to devem ser datas AAAA-MM-DD"])
    end
  end

  defp date(nil), do: {:ok, nil}

  defp date(text) do
    case Date.from_iso8601(text) do
      {:ok, date} -> {:ok, date}
      _ -> :error
    end
  end
end
