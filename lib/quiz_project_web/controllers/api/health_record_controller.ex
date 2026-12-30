defmodule QuizProjectWeb.Api.HealthRecordController do
  use QuizProjectWeb, :controller

  alias QuizProject.BodyMetrics
  alias QuizProject.BodyMetrics.HealthRecord
  alias QuizProjectWeb.Api.{Response, Serializer}
  alias QuizProjectWeb.ApiAuth

  @default_limit 200
  @max_limit 1000

  plug :require_read

  @doc "Registros do Samsung Health, paginados; `next_offset` nulo é o fim."
  def index(conn, params) do
    with {:ok, type} <- type(params["type"]),
         {:ok, from} <- date(params["from"]),
         {:ok, to} <- date(params["to"]),
         {:ok, limit} <- integer(params["limit"], @default_limit, 1..@max_limit),
         {:ok, offset} <- integer(params["offset"], 0, 0..1_000_000_000) do
      {records, total} =
        BodyMetrics.list_health_records(conn.assigns.current_user,
          type: type,
          from: from,
          to: to,
          limit: limit,
          offset: offset
        )

      next = offset + length(records)

      json(conn, %{
        data: Enum.map(records, &Serializer.health_record/1),
        total: total,
        next_offset: if(next < total, do: next)
      })
    else
      {:error, message} -> Response.validation(conn, [message])
    end
  end

  defp require_read(conn, _opts), do: ApiAuth.require_scope(conn, "body_metrics:read")

  defp type(nil), do: {:ok, nil}

  defp type(value) do
    if value in HealthRecord.types(),
      do: {:ok, value},
      else: {:error, "type precisa ser um de: " <> Enum.join(HealthRecord.types(), ", ")}
  end

  defp date(nil), do: {:ok, nil}

  defp date(text) do
    case Date.from_iso8601(text) do
      {:ok, date} -> {:ok, date}
      _ -> {:error, "from e to devem ser datas AAAA-MM-DD"}
    end
  end

  defp integer(nil, default, _range), do: {:ok, default}

  defp integer(text, _default, first..last//_) do
    case Integer.parse(text) do
      {value, ""} when value >= first and value <= last -> {:ok, value}
      _ -> {:error, "limit vai de 1 a #{@max_limit} e offset não pode ser negativo"}
    end
  end
end
