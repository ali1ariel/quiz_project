defmodule QuizProject.Priorities.ActivityPlans do
  @moduledoc """
  Planos de cronômetros ligados a atividades (`QuizProject.Priorities.ActivityPlan`):
  ligar, desligar e consultar nos dois sentidos. Fica fora de
  `QuizProject.Priorities` só para aquele módulo não crescer mais.

  Só o dono liga: atividade e plano precisam ser do ator.
  """
  require Ash.Query

  alias QuizProject.Plans
  alias QuizProject.Priorities
  alias QuizProject.Priorities.Activity
  alias QuizProject.Priorities.ActivityPlan

  @doc "Liga o plano à atividade. Repetir a mesma ligação é inofensivo."
  def link(%Activity{} = activity, plan_id, %{id: user_id} = actor) do
    with :ok <- Priorities.authorize_owner(activity, actor),
         {:ok, plan} <- owned_plan(plan_id, user_id) do
      case find(activity.id, plan.id) do
        nil ->
          ActivityPlan
          |> Ash.Changeset.for_create(
            :create,
            %{activity_id: activity.id, plan_id: plan.id},
            authorize?: false
          )
          |> Ash.create()

        existing ->
          {:ok, existing}
      end
    end
  end

  @doc "Desliga o plano da atividade."
  def unlink(%Activity{} = activity, plan_id, actor) do
    with :ok <- Priorities.authorize_owner(activity, actor) do
      case find(activity.id, plan_id) do
        nil -> {:error, :not_found}
        link -> Ash.destroy(link, authorize?: false)
      end
    end
  end

  @doc "Planos da atividade, na ordem em que foram ligados."
  def list_plans(activity_id) do
    ActivityPlan
    |> Ash.Query.filter(activity_id == ^activity_id)
    |> Ash.Query.sort(inserted_at: :asc)
    |> Ash.Query.load(:plan)
    |> Ash.read!(authorize?: false)
    |> Enum.map(& &1.plan)
  end

  @doc "Atividades do usuário ligadas ao plano, as mais recentes primeiro."
  def list_activities(plan_id, %{id: user_id}) do
    ActivityPlan
    |> Ash.Query.filter(plan_id == ^plan_id and activity.user_id == ^user_id)
    |> Ash.Query.load(activity: [item: :category, habit: [item: :category]])
    |> Ash.read!(authorize?: false)
    |> Enum.map(& &1.activity)
    |> Enum.sort_by(& &1.logical_date, {:desc, Date})
  end

  defp find(activity_id, plan_id) do
    ActivityPlan
    |> Ash.Query.filter(activity_id == ^activity_id and plan_id == ^plan_id)
    |> Ash.read_one!(authorize?: false)
  rescue
    Ash.Error.Invalid -> nil
  end

  defp owned_plan(plan_id, user_id) do
    owner_key = "user:#{user_id}"

    case Plans.get_plan(plan_id) do
      {:ok, %{owner_key: ^owner_key} = plan} -> {:ok, plan}
      {:ok, _} -> {:error, :unauthorized}
      {:error, _} -> {:error, :not_found}
    end
  end
end
