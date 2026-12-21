defmodule QuizProjectWeb.Mcp.PriorityTools do
  @moduledoc """
  Ferramentas MCP de Prioridades e do Kanban: categorias com suas
  prioridades, atividades de um dia e criação de atividade. É por aqui que
  uma IA descobre o id de uma prioridade (alvo de uma associação de rotina) e
  monta o dia de trabalho.
  """

  import QuizProjectWeb.Mcp.Result

  alias QuizProject.Priorities
  alias QuizProject.Priorities.ActivityPlans
  alias QuizProject.Priorities.Clock
  alias QuizProjectWeb.Mcp.Args

  @write_scope "priorities:write"

  @status_actions %{
    "start" => :start_activity,
    "todo" => :back_to_todo_activity,
    "complete" => :complete_activity,
    "not_done" => :mark_activity_not_done,
    "discard" => :discard_activity,
    "reopen" => :reopen_activity
  }

  def definitions do
    %{
      "list_categories" => %{
        description:
          "Lista as categorias do usuário, cada uma com suas prioridades (id, título, tipo, " <>
            "progresso). A prioridade \"Geral\" (general: true) é a de cada categoria que " <>
            "recebe atividades sem uma prioridade específica. Use os ids daqui em " <>
            "create_activity e nas associações de rotina.",
        scope: nil,
        properties: %{},
        required: []
      },
      "list_activities" => %{
        description:
          "Atividades do Kanban de um dia: hábitos e eventos do dia, tarefas avulsas em aberto " <>
            "com data no dia e as resolvidas nele. Cada uma traz status, coluna (flow), " <>
            "prioridade e categoria.",
        scope: nil,
        properties: %{
          "date" => %{type: "string", description: "Dia (YYYY-MM-DD). Padrão: hoje (Brasília)"},
          "to" => %{
            type: "string",
            description: "Fim de um intervalo (YYYY-MM-DD): lista de `date` até `to`, inclusive"
          },
          "status" => %{
            type: "string",
            enum: ["pendente", "concluida", "nao_cumprida", "descartada"],
            description: "Filtra por status"
          },
          "category_id" => %{type: "string", description: "Filtra por categoria principal"}
        },
        required: []
      },
      "create_activity" => %{
        description:
          "Cria uma atividade (tarefa avulsa) presa a uma prioridade, com a data do dia. " <>
            "Enquanto estiver em aberto ela aparece no Calendário nessa data e impede o dia " <>
            "de ser marcado como concluído.",
        scope: @write_scope,
        properties: %{
          "title" => %{type: "string", description: "Título da atividade"},
          "item_id" => %{
            type: "string",
            description: "ID da prioridade (veja list_categories). Sem ele, vira captura solta."
          },
          "date" => %{type: "string", description: "Dia da atividade (YYYY-MM-DD). Padrão: hoje"},
          "notes" => %{
            type: "string",
            description: "Notas, por exemplo o link do plano de cronômetros (/plans/<id>/run)"
          },
          "max_deadline" => %{type: "string", description: "Data limite opcional (YYYY-MM-DD)"},
          "plan_ids" => %{
            type: "array",
            items: %{type: "string"},
            description:
              "IDs de planos de cronômetros a ligar à atividade (veja list_plans). " <>
                "Aparecem no detalhe da atividade, como atalho para o plano."
          }
        },
        required: ["title"]
      },
      "update_activity" => %{
        description:
          "Altera título, notas e/ou data limite de uma atividade. Passe só o que muda.",
        scope: @write_scope,
        properties: %{
          "activity_id" => %{type: "string", description: "ID da atividade"},
          "title" => %{type: "string", description: "Novo título"},
          "notes" => %{type: "string", description: "Novas notas"},
          "max_deadline" => %{
            type: "string",
            description: "Nova data limite (YYYY-MM-DD); string vazia remove"
          }
        },
        required: ["activity_id"]
      },
      "set_activity_status" => %{
        description:
          "Move uma atividade no Kanban. Ações: start (Fazendo), todo (volta para A fazer), " <>
            "complete (concluída), not_done (não cumprida), discard (descartada, o jeito de " <>
            "\"apagar\" sem perder o histórico) e reopen (desfaz uma resolução).",
        scope: @write_scope,
        properties: %{
          "activity_id" => %{type: "string", description: "ID da atividade"},
          "action" => %{
            type: "string",
            enum: Map.keys(@status_actions) |> Enum.sort(),
            description: "O que fazer com a atividade"
          }
        },
        required: ["activity_id", "action"]
      },
      "link_activity_plan" => %{
        description:
          "Liga um plano de cronômetros a uma atividade já existente. Repetir é inofensivo.",
        scope: @write_scope,
        properties: %{
          "activity_id" => %{type: "string", description: "ID da atividade"},
          "plan_id" => %{type: "string", description: "ID do plano (veja list_plans)"}
        },
        required: ["activity_id", "plan_id"]
      },
      "unlink_activity_plan" => %{
        description: "Desliga um plano de uma atividade. Não apaga o plano.",
        scope: @write_scope,
        properties: %{
          "activity_id" => %{type: "string", description: "ID da atividade"},
          "plan_id" => %{type: "string", description: "ID do plano"}
        },
        required: ["activity_id", "plan_id"]
      },
      "create_category" => %{
        description:
          "Cria uma categoria. Ela já nasce com a prioridade \"Geral\", que recebe atividades " <>
            "sem prioridade específica (veja list_categories).",
        scope: @write_scope,
        properties: %{"name" => %{type: "string", description: "Nome da categoria"}},
        required: ["name"]
      },
      "create_priority" => %{
        description: "Cria uma prioridade (do tipo manual) dentro de uma categoria.",
        scope: @write_scope,
        properties: %{
          "category_id" => %{
            type: "string",
            description: "ID da categoria (veja list_categories)"
          },
          "title" => %{type: "string", description: "Título da prioridade"}
        },
        required: ["category_id", "title"]
      }
    }
  end

  def run("list_categories", _args, user) do
    items = user |> Priorities.list_items_including_general() |> Enum.group_by(& &1.category_id)

    categories =
      Enum.map(Priorities.list_categories(user), fn category ->
        %{
          id: category.id,
          name: category.name,
          items: items |> Map.get(category.id, []) |> Enum.map(&item/1)
        }
      end)

    ok(%{categories: categories})
  end

  def run("list_activities", args, user) do
    with {:ok, from} <- Args.date(args["date"], Clock.today()),
         {:ok, to} <- Args.date(args["to"], from),
         :ok <- check_range(from, to),
         {:ok, status} <- parse_status(args["status"]) do
      category_id = args["category_id"]

      activities =
        user
        |> Priorities.list_activities_between(from, to)
        |> Enum.filter(&(is_nil(category_id) or category_of(&1) == category_id))
        |> Enum.filter(&(is_nil(status) or &1.status == status))
        |> Enum.sort_by(&{&1.logical_date, &1.position}, fn {da, pa}, {db, pb} ->
          Date.compare(da, db) == :lt or (da == db and pa <= pb)
        end)
        |> Enum.map(&activity/1)

      ok(%{date: Date.to_iso8601(from), to: Date.to_iso8601(to), activities: activities})
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("create_activity", %{"title" => title} = args, user) do
    with {:ok, date} <- Args.date(args["date"], Clock.today()),
         {:ok, deadline} <- parse_optional_date(args["max_deadline"]),
         {:ok, plan_ids} <- parse_plan_ids(args["plan_ids"]),
         :ok <- check_plans(plan_ids, user),
         {:ok, created} <-
           Priorities.create_activity(user, activity_attrs(title, args, date, deadline)),
         {:ok, activity} <- Priorities.get_activity(created.id, user),
         :ok <- link_plans(activity, plan_ids, user) do
      ok(activity(Ash.load!(activity, [item: [:category]], authorize?: false)))
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("update_activity", %{"activity_id" => id} = args, user) do
    with {:ok, deadline} <- parse_deadline_change(args),
         {:ok, activity} <- Priorities.get_activity(id, user),
         {:ok, _} <- Priorities.update_activity(activity, update_attrs(args, deadline), user) do
      show_activity(id, user)
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("set_activity_status", %{"activity_id" => id, "action" => action}, user) do
    case Map.fetch(@status_actions, action) do
      {:ok, function} ->
        with {:ok, activity} <- Priorities.get_activity(id, user),
             {:ok, _} <- apply(Priorities, function, [activity, user]) do
          show_activity(id, user)
        else
          {:error, error} -> domain_error(error)
        end

      :error ->
        validation(["ação inválida: #{action}"])
    end
  end

  def run("link_activity_plan", %{"activity_id" => id, "plan_id" => plan_id}, user) do
    with {:ok, activity} <- Priorities.get_activity(id, user),
         {:ok, _} <- ActivityPlans.link(activity, plan_id, user) do
      show_activity(id, user)
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("unlink_activity_plan", %{"activity_id" => id, "plan_id" => plan_id}, user) do
    with {:ok, activity} <- Priorities.get_activity(id, user),
         :ok <- ActivityPlans.unlink(activity, plan_id, user) do
      show_activity(id, user)
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("create_category", %{"name" => name}, user) do
    case Priorities.create_category(user, %{name: String.trim(name)}) do
      {:ok, category} -> ok(%{id: category.id, name: category.name})
      {:error, error} -> domain_error(error)
    end
  end

  def run("create_priority", %{"category_id" => category_id, "title" => title}, user) do
    with {:ok, category} <- Priorities.get_category(category_id, user),
         {:ok, item} <-
           Priorities.create_item(user, category, %{item_type: :manual, title: String.trim(title)}) do
      ok(%{id: item.id, title: item.title, category: %{id: category.id, name: category.name}})
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run(_name, _args, _user), do: validation(["argumentos inválidos"])

  defp show_activity(id, user) do
    {:ok, activity} = Priorities.get_activity(id, user)

    ok(
      activity(
        Ash.load!(activity, [item: [:category], habit: [item: [:category]]], authorize?: false)
      )
    )
  end

  defp update_attrs(args, deadline) do
    %{}
    |> put_present(:title, args["title"] && String.trim(args["title"]))
    |> put_present(:notes, args["notes"])
    |> Map.merge(deadline)
  end

  # Ausente mantém a data limite; string vazia a remove.
  defp parse_deadline_change(%{"max_deadline" => ""}), do: {:ok, %{max_deadline: nil}}

  defp parse_deadline_change(%{"max_deadline" => value}) do
    with {:ok, date} <- Args.date(value, nil), do: {:ok, %{max_deadline: date}}
  end

  defp parse_deadline_change(_args), do: {:ok, %{}}

  defp parse_plan_ids(nil), do: {:ok, []}

  defp parse_plan_ids(ids) when is_list(ids) do
    if Enum.all?(ids, &is_binary/1),
      do: {:ok, Enum.uniq(ids)},
      else: {:error, ["plan_ids precisa ser uma lista de ids"]}
  end

  defp parse_plan_ids(_other), do: {:error, ["plan_ids precisa ser uma lista de ids"]}

  # Confere os planos antes de criar a atividade, para um id inválido não
  # deixar uma atividade criada pela metade.
  defp check_plans(plan_ids, user) do
    Enum.reduce_while(plan_ids, :ok, fn id, :ok ->
      case QuizProject.Plans.get_plan(id) do
        {:ok, %{owner_key: key}} when key == "user:" <> user.id -> {:cont, :ok}
        _ -> {:halt, {:error, :not_found}}
      end
    end)
  end

  defp link_plans(activity, plan_ids, user) do
    Enum.reduce_while(plan_ids, :ok, fn id, :ok ->
      case ActivityPlans.link(activity, id, user) do
        {:ok, _} -> {:cont, :ok}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end

  defp activity_attrs(title, args, date, deadline) do
    %{title: String.trim(title), logical_date: date}
    |> put_present(:item_id, args["item_id"])
    |> put_present(:notes, args["notes"])
    |> put_present(:max_deadline, deadline)
  end

  defp check_range(from, to) do
    if Date.compare(from, to) == :gt,
      do: {:error, ["`date` não pode ser depois de `to`"]},
      else: :ok
  end

  @statuses ~w(pendente concluida nao_cumprida descartada)

  defp parse_status(nil), do: {:ok, nil}
  defp parse_status(status) when status in @statuses, do: {:ok, String.to_existing_atom(status)}
  defp parse_status(_status), do: {:error, ["status inválido"]}

  defp put_present(map, _key, value) when value in [nil, ""], do: map
  defp put_present(map, key, value), do: Map.put(map, key, value)

  defp parse_optional_date(value), do: Args.date(value, nil)

  defp item(item) do
    {:percent, percent} = Priorities.progress_for_item(item)

    %{
      id: item.id,
      title: item.title,
      item_type: to_string(item.item_type),
      general: item.general,
      progress_percent: percent
    }
  end

  @doc false
  def category_of(%{item: %{category_id: id}}), do: id
  @doc false
  def category_of(%{habit: %{item: %{category_id: id}}}), do: id
  @doc false
  def category_of(_activity), do: nil

  @doc false
  def activity(activity) do
    owner = activity.item || (activity.habit && activity.habit.item)

    %{
      id: activity.id,
      title: activity.title,
      notes: activity.notes,
      kind: to_string(activity.kind),
      status: to_string(activity.status),
      flow: to_string(activity.flow),
      logical_date: Date.to_iso8601(activity.logical_date),
      resolved_date: activity.resolved_date && Date.to_iso8601(activity.resolved_date),
      max_deadline: activity.max_deadline && Date.to_iso8601(activity.max_deadline),
      habit_id: activity.habit_id,
      plans: Enum.map(ActivityPlans.list_plans(activity.id), &%{id: &1.id, name: &1.name}),
      item: owner && %{id: owner.id, title: owner.title},
      category: owner && owner.category && %{id: owner.category.id, name: owner.category.name}
    }
  end
end
