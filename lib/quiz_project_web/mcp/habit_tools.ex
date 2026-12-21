defmodule QuizProjectWeb.Mcp.HabitTools do
  @moduledoc """
  Ferramentas MCP de hábitos. Cada dia devido gera uma atividade (a
  ocorrência); para marcar o hábito como feito, use `set_activity_status` no
  id que vem em `today_activity` — a mesma ação do Kanban.
  """

  import QuizProjectWeb.Mcp.Result

  alias QuizProject.Priorities
  alias QuizProject.Priorities.Activity
  alias QuizProject.Priorities.Clock
  alias QuizProject.Priorities.Habit
  alias QuizProjectWeb.Mcp.Args

  require Ash.Query

  @write_scope "priorities:write"
  @frequencies %{"daily" => :daily, "weekly" => :weekly, "monthly" => :monthly}

  def definitions do
    %{
      "list_habits" => %{
        description:
          "Lista os hábitos ativos com a regra de frequência, a sequência atual e a " <>
            "ocorrência de hoje (today_activity, se o hábito é devido hoje). Gera as " <>
            "ocorrências de hoje, como a Tela do dia faz.",
        scope: nil,
        properties: %{},
        required: []
      },
      "create_habit" => %{
        description:
          "Cria um hábito preso a uma prioridade. Se for devido hoje, a ocorrência de hoje " <>
            "já nasce e vem em today_activity.",
        scope: @write_scope,
        properties: %{
          "item_id" => %{type: "string", description: "ID da prioridade (veja list_categories)"},
          "title" => %{type: "string", description: "Nome do hábito"},
          "frequency" => %{
            type: "string",
            enum: ["daily", "weekly", "monthly"],
            description: "Padrão: daily"
          },
          "weekdays" => %{
            type: "array",
            items: %{type: "integer"},
            description:
              "Para weekly: dias da semana, 1 (segunda) a 7 (domingo). Ex.: [1,2,3,4,5]"
          },
          "month_days" => %{
            type: "array",
            items: %{type: "integer"},
            description: "Para monthly: dias do mês, 1 a 31"
          },
          "starts_on" => %{type: "string", description: "Primeiro dia (YYYY-MM-DD). Padrão: hoje"}
        },
        required: ["item_id", "title"]
      },
      "archive_habit" => %{
        description: "Arquiva um hábito: para de gerar ocorrências e preserva o histórico.",
        scope: @write_scope,
        properties: %{"habit_id" => %{type: "string", description: "ID do hábito"}},
        required: ["habit_id"]
      }
    }
  end

  def run("list_habits", _args, user) do
    Priorities.ensure_today_habit_instances(user)

    habits =
      Habit
      |> Ash.Query.filter(user_id == ^user.id and is_nil(archived_at))
      |> Ash.Query.sort(inserted_at: :asc)
      |> Ash.read!(authorize?: false)

    ok(%{habits: Enum.map(habits, &habit/1)})
  end

  def run("create_habit", %{"item_id" => item_id, "title" => title} = args, user) do
    with {:ok, frequency} <- parse_frequency(args["frequency"]),
         {:ok, starts_on} <- Args.date(args["starts_on"], Clock.today()),
         {:ok, habit} <-
           Priorities.create_habit(user, %{
             item_id: item_id,
             title: String.trim(title),
             frequency: frequency,
             weekdays: args["weekdays"] || [],
             month_days: args["month_days"] || [],
             starts_on: starts_on
           }),
         :ok <- Priorities.ensure_today_habit_instance(habit, user) do
      ok(habit(habit))
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("archive_habit", %{"habit_id" => id}, user) do
    with {:ok, habit} <- Priorities.get_habit(id, user),
         {:ok, archived} <- Priorities.archive_habit(habit, user) do
      ok(habit(archived))
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run(_name, _args, _user), do: validation(["argumentos inválidos"])

  defp parse_frequency(nil), do: {:ok, :daily}

  defp parse_frequency(value) do
    case Map.fetch(@frequencies, value) do
      {:ok, frequency} -> {:ok, frequency}
      :error -> {:error, ["frequency precisa ser daily, weekly ou monthly"]}
    end
  end

  defp habit(habit) do
    %{
      id: habit.id,
      title: habit.title,
      item_id: habit.item_id,
      frequency: to_string(habit.frequency),
      weekdays: habit.weekdays,
      month_days: habit.month_days,
      starts_on: habit.starts_on && Date.to_iso8601(habit.starts_on),
      archived: not is_nil(habit.archived_at),
      streak: Priorities.habit_streak(habit.id),
      today_activity: today_activity(habit)
    }
  end

  defp today_activity(habit) do
    today = Clock.today()

    Activity
    |> Ash.Query.filter(habit_id == ^habit.id and logical_date == ^today)
    |> Ash.read_one!(authorize?: false)
    |> case do
      nil -> nil
      activity -> %{id: activity.id, title: activity.title, status: to_string(activity.status)}
    end
  end
end
