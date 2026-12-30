defmodule QuizProjectWeb.PlansExecutionLiveTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuizProject.PlanFixtures

  alias QuizProject.Clocks
  alias QuizProject.Clocks.History
  alias QuizProject.Plans
  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.Run

  setup :register_and_log_in_user

  @t0 ~U[2026-12-20 21:02:10.000000Z]

  defp plan_for(owner, name \\ "Treino") do
    {:ok, plan} = Plans.create_plan(owner, %{name: name, tree: warmup_tree()})
    plan
  end

  defp mine(user), do: "user:#{user.id}"

  defp clock_for(plan) do
    {:ok, snapshot} = Run.start_over(plan, Flatten.run(plan.tree).total_ms)
    snapshot.id
  end

  defp at(seconds, from \\ @t0), do: DateTime.add(from, seconds, :second)

  # Mesma cena dos testes de domínio: pausa, pulo para o Alongamento e fim.
  defp completed_run(plan) do
    id = clock_for(plan)
    {:ok, _} = Clocks.play(id, now: at(0))
    {:ok, _} = Clocks.pause(id, now: at(4))
    {:ok, _} = Clocks.play(id, now: at(10))
    {:ok, _} = Clocks.seek(id, 40_000, now: at(36))
    {:ok, _} = Clocks.snapshot(id, now: at(500))
    History.last_session(id)
  end

  defp stopped_run(plan, started_at \\ @t0) do
    id = clock_for(plan)
    {:ok, _} = Clocks.play(id, now: started_at)
    {:ok, _} = Clocks.reset(id, now: at(15, started_at))
    History.last_session(id)
  end

  describe "lista" do
    test "sem execuções mostra o estado vazio", %{conn: conn, user: user} do
      plan = plan_for(mine(user))
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/history")

      assert has_element?(view, "#executions-empty")
      assert has_element?(view, "#executions-summary", "0 execuções")
      assert has_element?(view, "#executions-run[href='/plans/#{plan.id}/run']")
    end

    test "mostra cada resultado; só as fechadas abrem o detalhe", %{conn: conn, user: user} do
      plan = plan_for(mine(user))
      done = completed_run(plan)
      stopped = stopped_run(plan, at(86_400))

      open_id = clock_for(plan)
      # Começa agora: com data fixa, o contador já teria vencido.
      {:ok, _} = Clocks.play(open_id, now: DateTime.utc_now())
      open = History.last_session(open_id)

      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/history")

      assert has_element?(view, "#executions-summary", "1:00 previstos · 3 execuções")
      assert has_element?(view, "#run-#{done.id}[href='/plans/#{plan.id}/history/#{done.id}']")
      assert has_element?(view, "#run-#{done.id}", "Concluído")
      assert has_element?(view, "#run-#{done.id}", "0:50 de 1:00")
      assert has_element?(view, "#run-#{done.id}", "1 pausa · 1 etapa pulada")
      assert has_element?(view, "#run-#{stopped.id}", "Parado")
      assert has_element?(view, "#run-#{stopped.id}", "Em 0:15 de 1:00")

      assert has_element?(view, "#run-#{open.id}", "Ainda não concluído")
      refute has_element?(view, "a#run-#{open.id}")
      refute has_element?(view, "#executions-empty:not(.hidden)")
    end

    test "mostra o horário de Brasília com segundos", %{conn: conn, user: user} do
      plan = plan_for(mine(user))
      session = completed_run(plan)

      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/history")
      assert has_element?(view, "#run-#{session.id}", "18:02:10")
    end

    test "rolar até o fim carrega os dias anteriores", %{conn: conn, user: user} do
      plan = plan_for(mine(user))
      sessions = for day <- 0..21, do: stopped_run(plan, at(-day * 86_400))

      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/history")

      newest = List.first(sessions)
      oldest = List.last(sessions)
      assert has_element?(view, "#run-#{newest.id}")
      refute has_element?(view, "#run-#{oldest.id}")

      render_hook(view, "load_more", %{})
      assert has_element?(view, "#run-#{oldest.id}")
      refute has_element?(view, "#executions-days[phx-viewport-bottom]")
    end

    test "plano de outra pessoa redireciona", %{conn: conn} do
      plan = plan_for("user:alheio")

      assert {:error, {:live_redirect, %{to: "/plans"}}} =
               live(conn, ~p"/plans/#{plan.id}/history")
    end

    test "o círculo de histórico do card leva até aqui", %{conn: conn, user: user} do
      plan = plan_for(mine(user))
      {:ok, view, _html} = live(conn, ~p"/plans")

      view
      |> element("#items-#{plan.id}-history")
      |> render_click()

      assert_redirect(view, ~p"/plans/#{plan.id}/history")
    end
  end

  describe "detalhe" do
    test "resumo, pausa e uma linha por etapa com a situação", %{conn: conn, user: user} do
      plan = plan_for(mine(user))
      session = completed_run(plan)

      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/history/#{session.id}")

      assert has_element?(view, "#execution-title", "dom 20/12, 18:02:10")
      assert has_element?(view, "#execution-summary", "18:02:10")
      assert has_element?(view, "#execution-summary", "até 18:03:06")
      assert has_element?(view, "#execution-summary", "0:50")
      assert has_element?(view, "#execution-summary", "em 1 pausa")
      assert has_element?(view, "#execution-summary", "1 pulada")

      assert has_element?(view, "#execution-timeline [role=img]")

      for index <- 0..5, do: assert(has_element?(view, "#step-#{index}"))
      refute has_element?(view, "#step-6")

      # Foco da 2ª volta (índice 3) foi cortado; o Descanso depois dele foi pulado.
      assert has_element?(view, "#step-3", "Parcial · 50%")
      assert has_element?(view, "#step-3", "18:02:41")
      assert has_element?(view, "#step-4", "Pulada")
      assert has_element?(view, "#step-4", "—")
      assert has_element?(view, "#step-0", "Completa")
      assert has_element?(view, "#execution-table tfoot", "−0:10")

      assert has_element?(view, "#execution-list li", "Alongamento")
    end

    test "execução parada mostra as etapas seguintes como não alcançadas", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(mine(user))
      session = stopped_run(plan)

      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/history/#{session.id}")

      assert has_element?(view, "#execution-title + span", "Parado")
      assert has_element?(view, "#step-2", "Não alcançada")
      refute has_element?(view, "#execution-table", "Pulada")
    end

    test "execução em andamento não abre", %{conn: conn, user: user} do
      plan = plan_for(mine(user))
      id = clock_for(plan)
      # Começa agora: com data antiga o contador já teria vencido, e a leitura
      # (inclusive a do atalho da barra) o encerraria.
      {:ok, _} = Clocks.play(id)
      session = History.last_session(id)

      assert {:error, {:live_redirect, %{to: "/plans"}}} =
               live(conn, ~p"/plans/#{plan.id}/history/#{session.id}")
    end

    test "execução de outra pessoa ou de outro plano não abre", %{conn: conn, user: user} do
      other = plan_for("user:alheio")
      theirs = stopped_run(other)

      assert {:error, {:live_redirect, %{to: "/plans"}}} =
               live(conn, ~p"/plans/#{other.id}/history/#{theirs.id}")

      mine_plan = plan_for(mine(user))

      assert {:error, {:live_redirect, %{to: "/plans"}}} =
               live(conn, ~p"/plans/#{mine_plan.id}/history/#{theirs.id}")
    end
  end
end
