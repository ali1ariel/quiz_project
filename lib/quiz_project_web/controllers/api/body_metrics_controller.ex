defmodule QuizProjectWeb.Api.BodyMetricsController do
  use QuizProjectWeb, :controller

  alias QuizProject.BodyMetrics
  alias QuizProjectWeb.Api.{Response, Serializer}
  alias QuizProjectWeb.ApiAuth

  plug :require_read when action in [:index, :show]
  plug :require_write when action in [:create, :update, :delete]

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

  def show(conn, %{"id" => id}) do
    case BodyMetrics.get_measurement(conn.assigns.current_user, id) do
      {:ok, measurement} -> Response.ok(conn, Serializer.body_measurement(measurement))
      {:error, error} -> Response.render_error(conn, error)
    end
  end

  def create(conn, params) do
    with {:ok, measured_at} <- BodyMetrics.parse_measured_at(params["measured_at"]),
         attrs =
           params
           |> BodyMetrics.values_from_params()
           |> Map.merge(%{measured_at: measured_at, source: "API"}),
         {:ok, measurement} <-
           BodyMetrics.create_measurement(conn.assigns.current_user, attrs) do
      Response.created(conn, Serializer.body_measurement(measurement))
    else
      {:error, error} -> render_error(conn, error)
    end
  end

  @doc "Muda só os campos enviados; `null` apaga o campo."
  def update(conn, %{"id" => id} = params) do
    changes = BodyMetrics.values_from_params(params)

    case BodyMetrics.update_measurement(conn.assigns.current_user, id, changes) do
      {:ok, measurement} -> Response.ok(conn, Serializer.body_measurement(measurement))
      {:error, error} -> render_error(conn, error)
    end
  end

  def delete(conn, %{"id" => id}) do
    case BodyMetrics.delete_measurement(conn.assigns.current_user, id) do
      :ok -> Response.no_content(conn)
      {:error, error} -> render_error(conn, error)
    end
  end

  # As regras da medição voltam do domínio como texto.
  defp render_error(conn, message) when is_binary(message),
    do: Response.validation(conn, [message])

  defp render_error(conn, error), do: Response.render_error(conn, error)

  defp require_read(conn, _opts), do: ApiAuth.require_scope(conn, "body_metrics:read")
  defp require_write(conn, _opts), do: ApiAuth.require_scope(conn, "body_metrics:write")

  defp date(nil), do: {:ok, nil}

  defp date(text) do
    case Date.from_iso8601(text) do
      {:ok, date} -> {:ok, date}
      _ -> :error
    end
  end
end
