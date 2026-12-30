defmodule QuizProjectWeb.Api.OpenScaleController do
  @moduledoc """
  Webhook do openScale-sync: um único POST para todos os eventos. Qualquer 2xx
  é sucesso para o app. `?openscale_user=` aceita só um perfil do celular.
  """
  use QuizProjectWeb, :controller

  alias QuizProject.BodyMetrics.OpenScale
  alias QuizProjectWeb.Api.Response
  alias QuizProjectWeb.ApiAuth

  plug :require_write

  def webhook(conn, params) do
    user = conn.assigns.current_user

    case OpenScale.handle(user, conn.body_params, params["openscale_user"]) do
      {:ok, count} -> Response.ok(conn, %{processed: count})
      {:error, message} -> Response.validation(conn, [message])
    end
  end

  defp require_write(conn, _opts), do: ApiAuth.require_scope(conn, "body_metrics:write")
end
