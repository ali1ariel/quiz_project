defmodule QuizProjectWeb.PlanExportController do
  @moduledoc "Baixa um plano do usuário logado como arquivo `.json` (ver `Plans.Transfer`)."
  use QuizProjectWeb, :controller

  alias QuizProject.Plans
  alias QuizProject.Plans.Transfer

  def show(conn, %{"id" => id}) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, plan} <- Plans.get_plan(uuid),
         true <- plan.owner_key == "user:#{conn.assigns.current_user.id}" do
      conn
      |> put_resp_content_type("application/json")
      |> put_resp_header(
        "content-disposition",
        ~s(attachment; filename="#{Transfer.filename(plan)}")
      )
      |> send_resp(200, Transfer.export_json(plan))
    else
      _ -> send_resp(conn, 404, "Plano não encontrado.")
    end
  end
end
