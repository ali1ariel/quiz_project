defmodule QuizProjectWeb.Api.HealthIngestController do
  @moduledoc """
  Ingestão do app Quizzes Health. A resposta vai sem o envelope `data` das
  outras rotas porque o app lê `accepted` e `removed` na raiz.
  """
  use QuizProjectWeb, :controller

  alias QuizProject.BodyMetrics.Ingest
  alias QuizProjectWeb.Api.Response
  alias QuizProjectWeb.ApiAuth

  plug :require_write

  def create(conn, _params) do
    case Ingest.run(conn.assigns.current_user, conn.body_params) do
      {:ok, counts} -> json(conn, counts)
      {:error, message} -> Response.validation(conn, [message])
    end
  end

  defp require_write(conn, _opts), do: ApiAuth.require_scope(conn, "body_metrics:write")
end
