defmodule QuizProject.Priorities.ActivityPlansTest do
  use QuizProject.DataCase, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Plans
  alias QuizProject.Priorities
  alias QuizProject.Priorities.ActivityPlans

  defp user(label) do
    {:ok, user} =
      QuizProject.Accounts.register_user(
        %{
          email: "#{label}#{System.unique_integer([:positive])}@teste.com",
          password: "senha12345"
        },
        authorize?: false
      )

    user
  end

  defp plan_for(user, name) do
    {:ok, plan} = Plans.create_plan("user:#{user.id}", %{name: name, tree: hiit_tree()})
    plan
  end

  defp activity_for(user, title) do
    {:ok, category} = Priorities.create_category(user, %{name: "Trabalho #{title}"})
    {:ok, item} = Priorities.create_item(user, category, %{item_type: :manual, title: "Rotina"})
    {:ok, activity} = Priorities.create_activity(user, %{title: title, item_id: item.id})
    activity
  end

  setup do
    dono = user("dono")
    %{dono: dono, atividade: activity_for(dono, "Foco")}
  end

  test "liga e desliga, e ligar de novo é inofensivo", %{dono: dono, atividade: atividade} do
    plano = plan_for(dono, "Pomodoro")

    assert {:ok, _} = ActivityPlans.link(atividade, plano.id, dono)
    assert {:ok, _} = ActivityPlans.link(atividade, plano.id, dono)
    assert [%{name: "Pomodoro"}] = ActivityPlans.list_plans(atividade.id)

    assert :ok = ActivityPlans.unlink(atividade, plano.id, dono)
    assert ActivityPlans.list_plans(atividade.id) == []
    assert {:error, :not_found} = ActivityPlans.unlink(atividade, plano.id, dono)
  end

  test "é N pra N: vários planos numa atividade e vários atividades num plano", %{
    dono: dono,
    atividade: atividade
  } do
    outra = activity_for(dono, "Revisão")
    pomodoro = plan_for(dono, "Pomodoro")
    treino = plan_for(dono, "Treino")

    for {activity, plan} <- [{atividade, pomodoro}, {atividade, treino}, {outra, pomodoro}] do
      {:ok, _} = ActivityPlans.link(activity, plan.id, dono)
    end

    assert atividade.id |> ActivityPlans.list_plans() |> Enum.map(& &1.name) == [
             "Pomodoro",
             "Treino"
           ]

    assert pomodoro.id
           |> ActivityPlans.list_activities(dono)
           |> Enum.map(& &1.title)
           |> Enum.sort() ==
             ["Foco", "Revisão"]
  end

  test "plano de outro usuário não liga", %{dono: dono, atividade: atividade} do
    alheio = user("alheio")
    plano_alheio = plan_for(alheio, "Alheio")

    assert {:error, :unauthorized} = ActivityPlans.link(atividade, plano_alheio.id, dono)
    assert {:error, :not_found} = ActivityPlans.link(atividade, Ecto.UUID.generate(), dono)
    assert {:error, :not_found} = ActivityPlans.link(atividade, "nao-e-uuid", dono)
    assert ActivityPlans.list_plans(atividade.id) == []
  end

  test "atividade de outro usuário não aceita ligação", %{atividade: atividade} do
    intruso = user("intruso")
    plano = plan_for(intruso, "Meu")

    assert {:error, :unauthorized} = ActivityPlans.link(atividade, plano.id, intruso)
  end

  test "do lado do plano só aparecem as atividades do próprio usuário", %{
    dono: dono,
    atividade: atividade
  } do
    plano = plan_for(dono, "Pomodoro")
    {:ok, _} = ActivityPlans.link(atividade, plano.id, dono)

    assert ActivityPlans.list_activities(plano.id, user("outro")) == []
  end

  test "apagar o plano ou a atividade desfaz a ligação", %{dono: dono, atividade: atividade} do
    plano = plan_for(dono, "Pomodoro")
    {:ok, _} = ActivityPlans.link(atividade, plano.id, dono)

    Ash.destroy!(plano, authorize?: false)
    assert ActivityPlans.list_plans(atividade.id) == []
  end
end
