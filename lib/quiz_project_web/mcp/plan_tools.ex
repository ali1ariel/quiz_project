defmodule QuizProjectWeb.Mcp.PlanTools do
  @moduledoc """
  Ferramentas MCP de leitura da execução dos planos de cronômetros: o que
  foi rodado, por quanto tempo e como terminou.
  """

  import QuizProjectWeb.Mcp.Result

  alias QuizProject.Clocks.History
  alias QuizProject.Plans

  @default_limit 20
  @max_limit 100

  def definitions do
    %{
      "list_plan_sessions" => %{
        description:
          "Execuções de um plano, das mais recentes às mais antigas: quando começou e " <>
            "terminou, tempo corrido, duração planejada e desfecho (completed = rodou até o " <>
            "fim, concluded = encerrado antes do fim com \"Concluir plano\", stopped = " <>
            "parado, in_progress = em andamento).",
        scope: nil,
        properties: %{
          "plan_id" => %{type: "string", description: "ID do plano (veja list_plans)"},
          "limit" => %{
            type: "integer",
            description: "Quantas execuções (1 a #{@max_limit}). Padrão: #{@default_limit}"
          }
        },
        required: ["plan_id"]
      }
    }
  end

  def run("list_plan_sessions", %{"plan_id" => id} = args, user) do
    limit = clamp(args["limit"])
    owner_key = "user:" <> user.id

    case Plans.get_plan(id) do
      {:ok, %{owner_key: ^owner_key} = plan} ->
        sessions = id |> History.plan_sessions_page(nil, limit) |> Enum.take(limit)

        ok(%{
          plan: %{id: plan.id, name: plan.name},
          total_sessions: History.count_plan_sessions(id),
          sessions: Enum.map(sessions, &session/1)
        })

      _ ->
        domain_error(:not_found)
    end
  end

  def run(_name, _args, _user), do: validation(["argumentos inválidos"])

  defp clamp(limit) when is_integer(limit), do: limit |> max(1) |> min(@max_limit)
  defp clamp(_limit), do: @default_limit

  defp session(session) do
    %{
      id: session.id,
      started_at: datetime(session.started_at),
      ended_at: datetime(session.ended_at),
      elapsed_ms: session.elapsed_ms,
      planned_ms: session.planned_ms,
      outcome: to_string(session.outcome)
    }
  end
end
