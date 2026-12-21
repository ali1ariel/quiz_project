defmodule QuizProjectWeb.Api.PlanController do
  use QuizProjectWeb, :controller

  alias QuizProject.Plans
  alias QuizProject.Plans.Transfer
  alias QuizProjectWeb.Api.{Response, Serializer}
  alias QuizProjectWeb.ApiAuth

  plug :require_write when action == :import

  @doc "Planos da conta (sem os arquivados), para descobrir o id a exportar."
  def index(conn, _params) do
    plans = conn.assigns.current_user |> owner_key() |> Plans.list_plans()
    Response.ok(conn, Enum.map(plans, &Serializer.plan/1))
  end

  @doc "Documento de exportação do plano (o mesmo que o botão Exportar baixa)."
  def export(conn, %{"id" => id}) do
    case fetch_owned(id, conn.assigns.current_user) do
      {:ok, plan} -> Response.ok(conn, Transfer.export(plan))
      :error -> Response.render_error(conn, :not_found)
    end
  end

  @doc "Cria um plano comum da conta a partir do documento de exportação (o body)."
  def import(conn, params) do
    case Transfer.import_map(owner_key(conn.assigns.current_user), params) do
      {:ok, plan} -> Response.created(conn, Serializer.plan(plan))
      {:error, errors} -> Response.render_error(conn, errors)
    end
  end

  # Plano de outra conta é "não encontrado", igual aos demais recursos da API.
  defp fetch_owned(id, user) do
    with {:ok, plan} <- Plans.get_plan(id),
         true <- plan.owner_key == owner_key(user) do
      {:ok, plan}
    else
      _ -> :error
    end
  end

  defp owner_key(user), do: "user:#{user.id}"

  defp require_write(conn, _opts), do: ApiAuth.require_scope(conn, "plans:write")
end
