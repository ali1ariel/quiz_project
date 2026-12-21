defmodule QuizProjectWeb.Mcp.DayTools do
  @moduledoc """
  Ferramentas MCP para planejar e fechar o dia: atrasadas, adiar e reagendar,
  checklist da atividade e resumos (do dia e de uma categoria).
  """

  import QuizProjectWeb.Mcp.Result

  alias QuizProject.Priorities
  alias QuizProject.Priorities.ActivityTask
  alias QuizProject.Priorities.Clock
  alias QuizProjectWeb.Mcp.Args
  alias QuizProjectWeb.Mcp.PriorityTools

  @write_scope "priorities:write"
  @default_summary_days 7

  def definitions do
    %{
      "list_overdue_activities" => %{
        description:
          "Atividades avulsas presas a uma prioridade que continuam em aberto com data " <>
            "anterior a hoje. É o que sobrou de dias passados: reagende com snooze_activity " <>
            "ou resolva com set_activity_status.",
        scope: nil,
        properties: %{"category_id" => %{type: "string", description: "Filtra por categoria"}},
        required: []
      },
      "snooze_activity" => %{
        description:
          "Adia uma atividade presa a uma prioridade: ela some da Tela do dia até a data " <>
            "informada, que precisa ser depois de hoje.",
        scope: @write_scope,
        properties: %{
          "activity_id" => %{type: "string", description: "ID da atividade"},
          "until" => %{type: "string", description: "Dia em que volta a aparecer (YYYY-MM-DD)"}
        },
        required: ["activity_id", "until"]
      },
      "clear_activity_snooze" => %{
        description: "Cancela o adiamento de uma atividade: ela volta à Tela do dia.",
        scope: @write_scope,
        properties: %{"activity_id" => %{type: "string", description: "ID da atividade"}},
        required: ["activity_id"]
      },
      "reschedule_event" => %{
        description:
          "Muda a data de um evento (atividade de kind \"evento\"). Atualiza também o " <>
            "Google Agenda, se estiver conectado.",
        scope: @write_scope,
        properties: %{
          "activity_id" => %{type: "string", description: "ID do evento"},
          "date" => %{type: "string", description: "Nova data (YYYY-MM-DD)"}
        },
        required: ["activity_id", "date"]
      },
      "list_activity_tasks" => %{
        description: "Checklist de uma atividade, na ordem.",
        scope: nil,
        properties: %{"activity_id" => %{type: "string", description: "ID da atividade"}},
        required: ["activity_id"]
      },
      "create_activity_task" => %{
        description: "Acrescenta um item ao checklist de uma atividade.",
        scope: @write_scope,
        properties: %{
          "activity_id" => %{type: "string", description: "ID da atividade"},
          "title" => %{type: "string", description: "Texto do item"}
        },
        required: ["activity_id", "title"]
      },
      "toggle_activity_task" => %{
        description: "Marca o item do checklist como feito, ou o reabre se já estava feito.",
        scope: @write_scope,
        properties: %{
          "activity_id" => %{type: "string", description: "ID da atividade"},
          "task_id" => %{type: "string", description: "ID do item (veja list_activity_tasks)"}
        },
        required: ["activity_id", "task_id"]
      },
      "delete_activity_task" => %{
        description: "Remove um item do checklist de uma atividade.",
        scope: @write_scope,
        properties: %{
          "activity_id" => %{type: "string", description: "ID da atividade"},
          "task_id" => %{type: "string", description: "ID do item"}
        },
        required: ["activity_id", "task_id"]
      },
      "get_day_summary" => %{
        description:
          "Resumo de um dia para a retrospectiva: contagem por status, as atividades e o " <>
            "registro de eventos do dia (o que foi concluído, descartado, renomeado…). " <>
            "Com category_id, olha só aquela categoria.",
        scope: nil,
        properties: %{
          "date" => %{type: "string", description: "Dia (YYYY-MM-DD). Padrão: hoje"},
          "category_id" => %{type: "string", description: "Filtra por categoria"}
        },
        required: []
      },
      "get_category_summary" => %{
        description:
          "Resumo de uma categoria num período: contagem por status, taxa de conclusão e " <>
            "quantas atividades foram concluídas em cada dia. Serve para comparar semanas.",
        scope: nil,
        properties: %{
          "category_id" => %{type: "string", description: "ID da categoria"},
          "from" => %{
            type: "string",
            description:
              "Início (YYYY-MM-DD). Padrão: #{@default_summary_days - 1} dias antes de `to`"
          },
          "to" => %{type: "string", description: "Fim (YYYY-MM-DD). Padrão: hoje"}
        },
        required: ["category_id"]
      }
    }
  end

  def run("list_overdue_activities", args, user) do
    category_id = args["category_id"]

    activities =
      user
      |> Priorities.list_overdue_activities(Clock.today())
      |> Enum.filter(&(is_nil(category_id) or PriorityTools.category_of(&1) == category_id))
      |> Enum.map(&PriorityTools.activity/1)

    ok(%{activities: activities})
  end

  def run("snooze_activity", %{"activity_id" => id, "until" => until}, user) do
    with {:ok, date} <- Args.required_date(until),
         {:ok, activity} <- Priorities.get_activity(id, user),
         {:ok, _} <- Priorities.snooze_activity(activity, date, user) do
      show(id, user)
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("clear_activity_snooze", %{"activity_id" => id}, user) do
    with {:ok, activity} <- Priorities.get_activity(id, user),
         {:ok, _} <- Priorities.clear_activity_snooze(activity, user) do
      show(id, user)
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("reschedule_event", %{"activity_id" => id, "date" => date}, user) do
    with {:ok, date} <- Args.required_date(date),
         {:ok, activity} <- Priorities.get_activity(id, user),
         {:ok, _} <- Priorities.reschedule_activity(activity, date, user) do
      show(id, user)
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("list_activity_tasks", %{"activity_id" => id}, user) do
    with {:ok, activity} <- Priorities.get_activity(id, user) do
      ok(%{tasks: Enum.map(Priorities.list_activity_tasks(activity.id), &task/1)})
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("create_activity_task", %{"activity_id" => id, "title" => title}, user) do
    with {:ok, activity} <- Priorities.get_activity(id, user),
         {:ok, _} <- Priorities.create_activity_task(activity, String.trim(title), user) do
      ok(%{tasks: Enum.map(Priorities.list_activity_tasks(activity.id), &task/1)})
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("toggle_activity_task", %{"activity_id" => id, "task_id" => task_id}, user) do
    with {:ok, activity} <- Priorities.get_activity(id, user),
         {:ok, task} <- find_task(activity, task_id),
         {:ok, _} <- Priorities.toggle_activity_task(task, activity, user) do
      ok(%{tasks: Enum.map(Priorities.list_activity_tasks(activity.id), &task/1)})
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("delete_activity_task", %{"activity_id" => id, "task_id" => task_id}, user) do
    with {:ok, activity} <- Priorities.get_activity(id, user),
         {:ok, task} <- find_task(activity, task_id),
         {:ok, _} <- Priorities.delete_activity_task(task, activity, user) do
      ok(%{tasks: Enum.map(Priorities.list_activity_tasks(activity.id), &task/1)})
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("get_day_summary", args, user) do
    with {:ok, date} <- Args.date(args["date"], Clock.today()) do
      category_id = args["category_id"]

      activities =
        user
        |> Priorities.list_activities_between(date, date)
        |> filter_category(category_id)

      logs =
        user
        |> Priorities.list_history_logs_for_date(date, category_id)
        |> Enum.map(&%{message: &1.message, at: datetime(&1.inserted_at)})

      ok(%{
        date: Date.to_iso8601(date),
        totals: count_by_status(activities),
        activities: Enum.map(activities, &PriorityTools.activity/1),
        events: logs
      })
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("get_category_summary", %{"category_id" => category_id} = args, user) do
    with {:ok, to} <- Args.date(args["to"], Clock.today()),
         {:ok, from} <- Args.date(args["from"], Date.add(to, 1 - @default_summary_days)),
         :ok <- check_range(from, to),
         {:ok, category} <- Priorities.get_category(category_id, user) do
      activities =
        user
        |> Priorities.list_activities_between(from, to)
        |> filter_category(category.id)

      totals = count_by_status(activities)
      resolved = totals.concluida + totals.nao_cumprida

      ok(%{
        category: %{id: category.id, name: category.name},
        from: Date.to_iso8601(from),
        to: Date.to_iso8601(to),
        totals: totals,
        completion_rate: if(resolved > 0, do: Float.round(totals.concluida / resolved, 3)),
        completed_per_day: completed_per_day(activities, from, to)
      })
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run(_name, _args, _user), do: validation(["argumentos inválidos"])

  defp show(id, user) do
    {:ok, activity} = Priorities.get_activity(id, user)

    ok(
      PriorityTools.activity(
        Ash.load!(activity, [item: [:category], habit: [item: [:category]]], authorize?: false)
      )
    )
  end

  defp find_task(activity, task_id) do
    case Ash.get(ActivityTask, task_id, authorize?: false) do
      {:ok, %{activity_id: activity_id} = task} when activity_id == activity.id -> {:ok, task}
      _ -> {:error, :not_found}
    end
  end

  defp check_range(from, to) do
    if Date.compare(from, to) == :gt,
      do: {:error, ["`from` não pode ser depois de `to`"]},
      else: :ok
  end

  defp filter_category(activities, nil), do: activities

  defp filter_category(activities, category_id),
    do: Enum.filter(activities, &(PriorityTools.category_of(&1) == category_id))

  defp count_by_status(activities) do
    base = %{pendente: 0, concluida: 0, nao_cumprida: 0, descartada: 0}

    Enum.reduce(activities, base, fn activity, acc ->
      Map.update(acc, activity.status, 1, &(&1 + 1))
    end)
  end

  defp completed_per_day(activities, from, to) do
    done =
      activities
      |> Enum.filter(&(&1.status == :concluida))
      |> Enum.frequencies_by(&(&1.resolved_date || &1.logical_date))

    from
    |> Date.range(to)
    |> Enum.map(&%{date: Date.to_iso8601(&1), completed: Map.get(done, &1, 0)})
  end

  defp task(task) do
    %{id: task.id, title: task.title, done: task.done, position: task.position}
  end
end
