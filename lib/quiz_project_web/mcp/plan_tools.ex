defmodule QuizProjectWeb.Mcp.PlanTools do
  @moduledoc """
  Ferramentas MCP dos planos de cronômetros: o histórico das execuções (o que
  foi rodado, por quanto tempo e como terminou), a edição e o arquivamento.
  """

  import QuizProjectWeb.Mcp.Result

  alias QuizProject.Clocks.History
  alias QuizProject.Plans
  alias QuizProject.Plans.Executions
  alias QuizProject.Plans.Transfer
  alias QuizProject.Plans.Tree
  alias QuizProjectWeb.Api.Serializer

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
      },
      "get_plan_session" => %{
        description:
          "Detalhe de uma execução encerrada: cada etapa (planejado, tempo real, status " <>
            "complete/partial/skipped/not_reached), as pausas e os totais. Execução em " <>
            "andamento não tem relatório.",
        scope: nil,
        properties: %{
          "plan_id" => %{type: "string", description: "ID do plano"},
          "session_id" => %{type: "string", description: "ID (veja list_plan_sessions)"}
        },
        required: ["plan_id", "session_id"]
      },
      "update_plan" => %{
        description:
          "Edita um plano. Só o que for enviado muda; tree substitui a árvore inteira " <>
            "(parta do export_plan). Template aceita só name e description; plano " <>
            "arquivado não é editável.",
        scope: "plans:write",
        properties: %{
          "plan_id" => %{type: "string", description: "ID do plano"},
          "name" => %{type: "string"},
          "description" => %{type: "string", description: "Vazio apaga a descrição"},
          "tree" => %{type: "array", description: "Árvore no formato do export_plan"},
          "sounds" => %{type: "object"}
        },
        required: ["plan_id"]
      },
      "set_plan_archived" => %{
        description:
          "Arquiva (some das listas, o histórico fica) ou desarquiva um plano. " <>
            "Os arquivados aparecem em list_plans com archived=true.",
        scope: "plans:write",
        properties: %{
          "plan_id" => %{type: "string", description: "ID do plano"},
          "archived" => %{type: "boolean"}
        },
        required: ["plan_id", "archived"]
      }
    }
  end

  def run("list_plan_sessions", %{"plan_id" => id} = args, user) do
    limit = clamp(args["limit"])

    case owned_plan(id, user) do
      {:ok, plan} ->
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

  def run("get_plan_session", %{"plan_id" => id, "session_id" => session_id}, user) do
    with {:ok, plan} <- owned_plan(id, user),
         {:ok, %{session: session, report: report}} <- Executions.get(plan.id, session_id) do
      ok(%{
        plan: %{id: plan.id, name: plan.name},
        session: session(session),
        report: report(report)
      })
    else
      _ -> domain_error(:not_found)
    end
  end

  def run("update_plan", %{"plan_id" => id} = args, user) do
    with {:ok, plan} <- owned_plan(id, user),
         :ok <- check_types(args),
         {:ok, updated} <- update(plan, args) do
      ok(Serializer.plan(updated))
    else
      {:error, reason} -> update_error(reason)
    end
  end

  def run("set_plan_archived", %{"plan_id" => id, "archived" => archived?}, user)
      when is_boolean(archived?) do
    with {:ok, plan} <- owned_plan(id, user),
         {:ok, plan} <- set_archived(plan, archived?) do
      ok(Serializer.plan(plan))
    else
      {:error, reason} -> domain_error(reason)
    end
  end

  def run(_name, _args, _user), do: validation(["argumentos inválidos"])

  defp owned_plan(id, user) do
    owner_key = "user:" <> user.id

    case Plans.get_plan(id) do
      {:ok, %{owner_key: ^owner_key} = plan} -> {:ok, plan}
      _ -> {:error, :not_found}
    end
  end

  # Repetir o pedido não é erro: já está como se quer.
  defp set_archived(plan, archived?) do
    cond do
      Plans.archived?(plan) == archived? -> {:ok, plan}
      archived? -> Plans.archive_plan(plan)
      true -> Plans.unarchive_plan(plan)
    end
  end

  defp check_types(args) do
    checks = [
      {"name", &is_binary/1},
      {"description", &is_binary/1},
      {"tree", &(is_list(&1) and Enum.all?(&1, fn node -> is_map(node) end))},
      {"sounds", &is_map/1}
    ]

    case for({key, valid?} <- checks, Map.has_key?(args, key), !valid?.(args[key]), do: key) do
      [] -> :ok
      invalid -> {:error, {:invalid_args, invalid}}
    end
  end

  # Um template só muda nome e descrição; árvore e sons vão para `update_plan/2`,
  # que o recusa.
  defp update(%{template: template?} = plan, args) do
    attrs = %{
      name: Map.get(args, "name", plan.name),
      description: Map.get(args, "description", plan.description)
    }

    if template? and not Map.has_key?(args, "tree") and not Map.has_key?(args, "sounds") do
      Plans.update_details(plan, attrs)
    else
      tree =
        case args do
          %{"tree" => tree} -> Tree.regenerate_ids(tree)
          _ -> plan.tree
        end

      Plans.update_plan(plan, Map.merge(attrs, %{tree: tree, sounds: args["sounds"]}))
    end
  end

  defp update_error(:not_found), do: domain_error(:not_found)
  defp update_error(:archived), do: conflict("plan_archived")
  defp update_error(:template_readonly), do: conflict("template_readonly")

  defp update_error({:invalid_args, keys}),
    do: validation(["tipo inválido: " <> Enum.join(keys, ", ")])

  defp update_error(reason) when is_atom(reason), do: validation([Transfer.message(reason)])
  defp update_error(error), do: domain_error(error)

  defp report(report) do
    %{
      active_ms: report.active_ms,
      planned_ms: report.planned_ms,
      wall_ms: report.wall_ms,
      paused_ms: report.paused_ms,
      pause_count: report.pause_count,
      step_count: report.step_count,
      executed_count: report.executed_count,
      skipped_count: report.skipped_count,
      steps:
        Enum.map(report.steps, fn step ->
          %{
            index: step.index,
            name: step.name,
            path: step.path,
            planned_ms: step.planned_ms,
            real_ms: step.real_ms,
            diff_ms: step.diff_ms,
            pct: step.pct,
            status: to_string(step.status),
            started_at: datetime(step.started_at)
          }
        end),
      pauses: Enum.map(report.pauses, &%{at: datetime(&1.at), position_ms: &1.pos_ms, ms: &1.ms})
    }
  end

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
