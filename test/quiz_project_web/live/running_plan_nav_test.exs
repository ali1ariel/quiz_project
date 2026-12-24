defmodule QuizProjectWeb.RunningPlanNavTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuizProject.PlanFixtures

  alias QuizProject.Clocks
  alias QuizProject.Plans
  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.Run
  alias QuizProject.Priorities
  alias QuizProject.Priorities.ActivityPlans

  setup :register_and_log_in_user

  defp start_plan(owner_key, name) do
    {:ok, plan} = Plans.create_plan(owner_key, %{name: name, tree: hiit_tree()})
    {:ok, snapshot} = Run.current(plan, Flatten.run(plan.tree).total_ms)
    {:ok, running} = Clocks.play(snapshot.id)
    {plan, running}
  end

  describe "Run.active/1" do
    test "sem execução em andamento é nil", %{user: user} do
      {:ok, _plan} = Plans.create_plan("user:#{user.id}", %{name: "Parado", tree: hiit_tree()})

      assert Run.active(user) == nil
    end

    test "devolve a execução rodando ou pausada do usuário", %{user: user} do
      {plan, running} = start_plan("user:#{user.id}", "Foco")

      assert %{plan_id: plan_id, name: "Foco", status: :running} = Run.active(user)
      assert plan_id == plan.id

      {:ok, _} = Clocks.pause(running.id)
      assert %{status: :paused} = Run.active(user)

      {:ok, _} = Clocks.reset(running.id)
      assert Run.active(user) == nil
    end

    test "ignora a execução de outro usuário", %{user: user} do
      start_plan("user:outro", "Alheio")

      assert Run.active(user) == nil
    end

    test "a que está rodando vem antes da pausada", %{user: user} do
      {_plan, paused} = start_plan("user:#{user.id}", "Pausado")
      {:ok, _} = Clocks.pause(paused.id)
      start_plan("user:#{user.id}", "Rodando")

      assert %{name: "Rodando", status: :running} = Run.active(user)
    end
  end

  describe "atalho na barra" do
    test "aparece em outras telas, leva à execução e some ao parar", %{conn: conn, user: user} do
      {_plan, running} = start_plan("user:#{user.id}", "Foco")

      {:ok, view, _html} = live(conn, ~p"/priorities")

      assert has_element?(view, "#running-plan[data-status=running]")
      assert has_element?(view, "#running-plan-open")

      {:ok, _} = Clocks.pause(running.id)
      assert has_element?(view, "#running-plan[data-status=paused]")

      {:ok, _} = Clocks.reset(running.id)
      refute has_element?(view, "#running-plan")
    end

    test "não aparece sem plano em execução", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/priorities")

      refute has_element?(view, "#running-plan")
    end

    test "não aparece na tela da própria execução, mas aparece na de outro plano", %{
      conn: conn,
      user: user
    } do
      {plan, _running} = start_plan("user:#{user.id}", "Foco")
      {:ok, other} = Plans.create_plan("user:#{user.id}", %{name: "Outro", tree: hiit_tree()})

      {:ok, own, _html} = live(conn, ~p"/plans/#{plan.id}/run")
      refute has_element?(own, "#running-plan")

      {:ok, elsewhere, _html} = live(conn, ~p"/plans/#{other.id}/run")
      assert has_element?(elsewhere, "#running-plan")
    end

    test "o pedido de releitura do cliente atualiza o atalho", %{conn: conn, user: user} do
      {_plan, running} = start_plan("user:#{user.id}", "Foco")
      {:ok, view, _html} = live(conn, ~p"/priorities")

      {:ok, _} = Clocks.reset(running.id)
      render_hook(view, "running_plan_check", %{})

      refute has_element?(view, "#running-plan")
    end
  end

  describe "resumo" do
    defp linked_activity(user, plan, title) do
      {:ok, category} = Priorities.create_category(user, %{name: "Cat #{title}"})
      {:ok, item} = Priorities.create_item(user, category, %{item_type: :manual, title: "Rotina"})
      {:ok, activity} = Priorities.create_activity(user, %{title: title, item_id: item.id})
      {:ok, _} = ActivityPlans.link(activity, plan.id, user)
      activity
    end

    test "traz a etapa atual e as próximas", %{conn: conn, user: user} do
      {_plan, _running} = start_plan("user:#{user.id}", "Foco")
      {:ok, view, _html} = live(conn, ~p"/priorities")

      refute has_element?(view, "#running-plan-summary")

      view |> element("#running-plan-open") |> render_click()

      assert has_element?(view, "#running-plan-summary #running-plan-time")
      assert has_element?(view, "#running-plan-upcoming")
      assert has_element?(view, "#running-plan-go")
      refute has_element?(view, "#running-plan-panel-toggle")

      view |> element("#running-plan-modal-toggle") |> render_click()
      assert has_element?(view, "#running-plan[data-status=paused]")
      assert has_element?(view, "#running-plan-summary")

      render_hook(view, "rp_close", %{})
      refute has_element?(view, "#running-plan-summary")
    end

    test "parada automática: o chip explica e o play segue dali", %{conn: conn, user: user} do
      tree = QuizProject.Plans.Tree.put_field(hiit_tree(), "foco", "pause_at_end", true)
      {:ok, plan} = Plans.create_plan("user:#{user.id}", %{name: "Com pausa", tree: tree})
      {:ok, snapshot} = Run.current(plan, Flatten.run(plan.tree).total_ms)
      {:ok, running} = Run.play(snapshot.id, now: DateTime.add(DateTime.utc_now(), -60, :second))

      # Passados 60s, a execução parou sozinha no fim do Foco (40s).
      assert {:ok, %{status: :paused, elapsed_ms: 40_000}} = Clocks.snapshot(running.id)
      assert %{status: :paused, auto_paused?: true} = Run.active(user)

      {:ok, view, _html} = live(conn, ~p"/priorities")
      render_hook(view, "rp_open", %{})
      assert has_element?(view, "#running-plan-chip", "Pausa ao terminar")

      view |> element("#running-plan-toggle") |> render_click()
      assert has_element?(view, "#running-plan[data-status=running]")
      assert %{status: :running, auto_paused?: false, elapsed_ms: elapsed} = Run.active(user)
      assert elapsed >= 40_000
    end

    test "o botão da pílula pausa e retoma", %{conn: conn, user: user} do
      {_plan, running} = start_plan("user:#{user.id}", "Foco")
      {:ok, view, _html} = live(conn, ~p"/priorities")

      view |> element("#running-plan-toggle") |> render_click()
      assert has_element?(view, "#running-plan[data-status=paused]")
      assert {:ok, %{status: :paused}} = Clocks.snapshot(running.id)

      view |> element("#running-plan-toggle") |> render_click()
      assert has_element?(view, "#running-plan[data-status=running]")
    end

    test "conclui atividade e item do checklist, de forma independente", %{
      conn: conn,
      user: user
    } do
      {plan, _running} = start_plan("user:#{user.id}", "Foco")
      activity = linked_activity(user, plan, "Estudar")
      {:ok, task} = Priorities.create_activity_task(activity, "Ler capítulo", user)

      {:ok, view, _html} = live(conn, ~p"/priorities")
      view |> element("#running-plan-open") |> render_click()
      view |> element("#running-plan-panel-toggle") |> render_click()

      assert has_element?(view, "#running-plan-activities #rp-activity-check-#{activity.id}")

      view |> element("#rp-task-check-#{task.id}") |> render_click()
      assert [%{done: true}] = Priorities.list_activity_tasks(activity.id)
      assert {:ok, %{status: :pendente}} = Priorities.get_activity(activity.id, user)

      view |> element("#rp-activity-check-#{activity.id}") |> render_click()
      assert {:ok, %{status: :concluida}} = Priorities.get_activity(activity.id, user)
      assert has_element?(view, ~s|#rp-activity-check-#{activity.id}[aria-checked=true]|)

      view |> element("#rp-activity-check-#{activity.id}") |> render_click()
      assert {:ok, %{status: :pendente}} = Priorities.get_activity(activity.id, user)
    end

    test "atividade de outro plano ou de outro usuário não é alterada", %{user: user} do
      {plan, _} = start_plan("user:#{user.id}", "Foco")

      {:ok, other_plan} =
        Plans.create_plan("user:#{user.id}", %{name: "Outro", tree: hiit_tree()})

      unlinked = linked_activity(user, other_plan, "De outro plano")

      assert {:error, :not_found} = Run.toggle_activity(plan.id, unlinked.id, user)

      assert {:error, :not_found} =
               Run.toggle_task(plan.id, unlinked.id, Ecto.UUID.generate(), user)

      assert {:ok, %{status: :pendente}} = Priorities.get_activity(unlinked.id, user)
    end
  end

  describe "aba de atividades na execução" do
    test "troca entre Fila e Atividades e conclui pela própria tela", %{conn: conn, user: user} do
      {plan, _running} = start_plan("user:#{user.id}", "Foco")
      {:ok, category} = Priorities.create_category(user, %{name: "Cat"})
      {:ok, item} = Priorities.create_item(user, category, %{item_type: :manual, title: "Rotina"})
      {:ok, activity} = Priorities.create_activity(user, %{title: "Estudar", item_id: item.id})
      {:ok, _} = ActivityPlans.link(activity, plan.id, user)

      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/run")

      assert has_element?(view, "#run-side [data-queue]")
      refute has_element?(view, "#run-activities")

      view |> element("#run-tab-activities") |> render_click()
      refute has_element?(view, "#run-side [data-queue]")
      assert has_element?(view, "#run-activities #run-activity-check-#{activity.id}")

      view |> element("#run-activity-check-#{activity.id}") |> render_click()
      assert {:ok, %{status: :concluida}} = Priorities.get_activity(activity.id, user)

      view |> element("#run-tab-queue") |> render_click()
      assert has_element?(view, "#run-side [data-queue]")
    end

    test "sem atividades ligadas mostra o vazio", %{conn: conn, user: user} do
      {plan, _running} = start_plan("user:#{user.id}", "Foco")
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/run")

      view |> element("#run-tab-activities") |> render_click()
      assert has_element?(view, "#run-activities-empty")
    end
  end

  describe "plano concluído" do
    test "a pílula vira o aviso verde com link para a tela final", %{conn: conn, user: user} do
      {plan, running} = start_plan("user:#{user.id}", "Foco")
      {:ok, view, _html} = live(conn, ~p"/priorities")
      assert has_element?(view, "#running-plan")

      {:ok, _} = Clocks.conclude(running.id)

      refute has_element?(view, "#running-plan")
      assert has_element?(view, ~s|#running-plan-done[href="/plans/#{plan.id}/run"]|)
      assert %{status: :finished} = Run.finished(user)
    end

    test "execução parada ou de outro usuário não gera o aviso", %{conn: conn, user: user} do
      {_plan, running} = start_plan("user:outro", "Alheio")
      {:ok, _} = Clocks.conclude(running.id)

      {:ok, view, _html} = live(conn, ~p"/priorities")
      refute has_element?(view, "#running-plan-done")
      assert Run.finished(user) == nil
    end
  end
end
