defmodule QuizProjectWeb.PlansRunLiveTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuizProject.PlanFixtures

  alias QuizProject.Clocks
  alias QuizProject.Plans
  alias QuizProject.Plans.Run

  setup :register_and_log_in_user

  defp plan_for(user) do
    {:ok, plan} =
      Plans.create_plan("user:#{user.id}", %{name: "HIIT curto", tree: hiit_tree()})

    plan
  end

  defp run_path(plan), do: ~p"/plans/#{plan.id}/run"

  test "plano de outro usuário redireciona", %{conn: conn} do
    {:ok, plan} = Plans.create_plan("user:outro", %{name: "Alheio", tree: hiit_tree()})

    assert {:error, {:live_redirect, %{to: "/plans"}}} = live(conn, run_path(plan))
  end

  test "template não executa: volta para a lista com aviso", %{conn: conn, user: user} do
    {:ok, plan} =
      Plans.create_plan("user:#{user.id}", %{name: "Modelo", tree: hiit_tree(), template: true})

    assert {:error, {:live_redirect, %{to: "/plans", flash: flash}}} = live(conn, run_path(plan))
    assert flash["error"] =~ "template"
  end

  test "pronto: resumo e botão de iniciar", %{conn: conn, user: user} do
    plan = plan_for(user)
    {:ok, view, _html} = live(conn, run_path(plan))

    assert has_element?(view, "#run-ready")
    assert has_element?(view, "#run-total", "7:00")
    assert has_element?(view, "#run-start")
    refute has_element?(view, "#run-live")
  end

  test "iniciar mostra a primeira etapa; pausar e retomar alternam o botão", %{
    conn: conn,
    user: user
  } do
    plan = plan_for(user)
    {:ok, view, _html} = live(conn, run_path(plan))

    view |> element("#run-start") |> render_click()

    assert has_element?(view, "#run-live[data-status=running][data-step-index='0']")
    assert has_element?(view, "#run-step-name", "Foco")
    assert has_element?(view, "#run-path", "Série · volta 1 de 5 › Tabata")
    assert has_element?(view, "#run-upcoming-0", "Pausa")

    view |> element("#run-toggle") |> render_click()
    assert has_element?(view, "#run-live[data-status=paused]")
    assert has_element?(view, "#run-status", "Pausado")

    view |> element("#run-toggle") |> render_click()
    assert has_element?(view, "#run-live[data-status=running]")
  end

  test "contagem dos 3 últimos segundos: some do player na etapa do cronômetro em mudo", %{
    conn: conn,
    user: user
  } do
    tree = QuizProject.Plans.Tree.put_field(hiit_tree(), "foco", "mute_countdown", true)
    {:ok, plan} = Plans.create_plan("user:#{user.id}", %{name: "Com mudo", tree: tree})
    {:ok, view, _html} = live(conn, run_path(plan))

    view |> element("#run-start") |> render_click()

    # Etapa 0 é o Foco, em mudo: sem bip, mas o alerta de fim segue valendo.
    assert has_element?(view, "#run-live[data-step-index='0']")
    refute has_element?(view, "#run-live[data-countdown-sound]")
    assert has_element?(view, "#run-live[data-alert-sound]")

    # Etapa 1 é a Pausa, que não está em mudo: o bip volta.
    view |> element("#run-next") |> render_click()
    assert has_element?(view, "#run-live[data-step-index='1']")
    assert has_element?(view, ~s(#run-live[data-countdown-sound="correct-answer-tone"]))
  end

  test "próxima, anterior e pular pela fila", %{conn: conn, user: user} do
    plan = plan_for(user)
    {:ok, view, _html} = live(conn, run_path(plan))
    view |> element("#run-start") |> render_click()

    view |> element("#run-next") |> render_click()
    assert has_element?(view, "#run-live[data-step-index='1']")
    assert has_element?(view, "#run-step-name", "Pausa")

    view |> element("#run-prev") |> render_click()
    assert has_element?(view, "#run-live[data-step-index='0']")

    view |> element("#queue-step-10") |> render_click()
    assert has_element?(view, "#run-live[data-step-index='10']")
    assert has_element?(view, "#run-step-name", "Descanso")
    assert has_element?(view, "#run-position", "Etapa 11 de 11")
  end

  test "próxima na última etapa conclui o plano; de novo volta ao pronto", %{
    conn: conn,
    user: user
  } do
    plan = plan_for(user)
    {:ok, view, _html} = live(conn, run_path(plan))
    view |> element("#run-start") |> render_click()
    view |> element("#queue-step-10") |> render_click()

    view |> element("#run-next") |> render_click()
    assert has_element?(view, "#run-done")
    refute has_element?(view, "#run-live")

    # A execução que acabou de fechar fica a um toque, com o resumo.
    assert has_element?(view, "#run-view-execution[href^='/plans/#{plan.id}/history/']")

    view |> element("#run-again") |> render_click()
    assert has_element?(view, "#run-ready")
  end

  test "encerrar volta ao pronto", %{conn: conn, user: user} do
    plan = plan_for(user)
    {:ok, view, _html} = live(conn, run_path(plan))
    view |> element("#run-start") |> render_click()

    view |> element("#run-reset") |> render_click()
    assert has_element?(view, "#run-ready")
  end

  test "modo foco abre e fecha", %{conn: conn, user: user} do
    plan = plan_for(user)
    {:ok, view, _html} = live(conn, run_path(plan))
    view |> element("#run-start") |> render_click()

    view |> element("#run-focus-open") |> render_click()
    assert has_element?(view, "#run-focus #focus-time")

    view |> element("#run-focus-close") |> render_click()
    refute has_element?(view, "#run-focus")
  end

  test "fila em folha no mobile resume concluídas", %{conn: conn, user: user} do
    plan = plan_for(user)
    {:ok, view, _html} = live(conn, run_path(plan))
    view |> element("#run-start") |> render_click()
    view |> element("#queue-step-3") |> render_click()

    view |> element("#run-queue-open") |> render_click()
    assert has_element?(view, "#run-sheet")
    assert has_element?(view, "#run-sheet-done", "3 etapas concluídas")
    refute has_element?(view, "#sheet-step-2")

    view |> element("#sheet-step-5") |> render_click()
    refute has_element?(view, "#run-sheet")
    assert has_element?(view, "#run-live[data-step-index='5']")
  end

  test "alternar foco não muda a âncora de tempo do hook", %{conn: conn, user: user} do
    plan = plan_for(user)
    {:ok, view, _html} = live(conn, run_path(plan))
    view |> element("#run-start") |> render_click()

    anchor = fn ->
      view
      |> element("#run-live")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.attribute("data-snapshot-at")
    end

    before = anchor.()

    view |> element("#run-focus-open") |> render_click()
    view |> element("#run-sound") |> render_click()

    assert before != [] and anchor.() == before
  end

  test "outro dispositivo vê a mudança pelo PubSub", %{conn: conn, user: user} do
    plan = plan_for(user)
    {:ok, view, _html} = live(conn, run_path(plan))

    {:ok, %{id: id}} = Run.current(plan, 420_000)
    {:ok, _} = Clocks.play(id)
    {:ok, _} = Clocks.seek(id, 70_000)

    assert has_element?(view, "#run-live[data-step-index='2']")
  end

  describe "pausa ao terminar" do
    # Foco (0-40s) marcado: a execução para aos 40s e espera o play.
    defp marked_plan(user) do
      tree = QuizProject.Plans.Tree.put_field(hiit_tree(), "foco", "pause_at_end", true)
      {:ok, plan} = Plans.create_plan("user:#{user.id}", %{name: "Com pausa", tree: tree})
      plan
    end

    test "a marca aparece na lista do pronto e na fila", %{conn: conn, user: user} do
      plan = marked_plan(user)
      {:ok, view, _html} = live(conn, run_path(plan))

      assert has_element?(view, ~s(#run-steps [title="Pausa ao terminar"]))

      view |> element("#run-start") |> render_click()
      assert has_element?(view, ~s(#queue-step-0 [title="Pausa ao terminar"]))
      refute has_element?(view, ~s(#queue-step-1 [title="Pausa ao terminar"]))
    end

    test "ao fim da etapa a execução para sozinha e o play segue dali", %{
      conn: conn,
      user: user
    } do
      plan = marked_plan(user)
      {:ok, view, _html} = live(conn, run_path(plan))

      view |> element("#run-start") |> render_click()
      assert has_element?(view, "#run-live[data-status=running][data-step-index='0']")
      refute has_element?(view, "#run-auto-paused")

      # O tempo passa do fim do Foco: ler o contador grava a parada e avisa a tela.
      {:ok, %{id: id}} = Run.current(plan, 420_000)
      later = DateTime.add(DateTime.utc_now(), 60, :second)

      assert {:ok, %{status: :paused, elapsed_ms: 40_000}} = Clocks.snapshot(id, now: later)

      assert has_element?(view, "#run-live[data-status=paused][data-step-index='1']")
      assert has_element?(view, "#run-auto-paused")
      assert has_element?(view, "#run-step-name", "Pausa")

      view |> element("#run-toggle") |> render_click()
      assert has_element?(view, "#run-live[data-status=running][data-step-index='1']")
      refute has_element?(view, "#run-auto-paused")
    end

    test "pausa à mão não mostra o aviso da parada automática", %{conn: conn, user: user} do
      plan = marked_plan(user)
      {:ok, view, _html} = live(conn, run_path(plan))

      view |> element("#run-start") |> render_click()
      view |> element("#run-toggle") |> render_click()

      assert has_element?(view, "#run-live[data-status=paused]")
      refute has_element?(view, "#run-auto-paused")
    end
  end

  describe "concluir antes do fim" do
    test "o botão só aparece com a execução em andamento", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, run_path(plan))

      refute has_element?(view, "#run-conclude")

      view |> element("#run-start") |> render_click()
      assert has_element?(view, "#run-conclude")
    end

    test "conclui o plano incompleto, registra e mostra que foi antes do fim", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, run_path(plan))

      view |> element("#run-start") |> render_click()
      view |> element("#run-conclude") |> render_click()

      assert has_element?(view, "#run-done")
      assert has_element?(view, "#run-done-early")
      refute has_element?(view, "#run-conclude")

      assert [%{outcome: :concluded, plan_id: plan_id}] =
               Clocks.list_sessions(Run.owner_key(plan))

      assert plan_id == plan.id
    end

    test "execução concluída antes do fim aparece no histórico do plano", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, run_path(plan))
      view |> element("#run-start") |> render_click()
      view |> element("#run-conclude") |> render_click()

      {:ok, history, _html} = live(conn, ~p"/plans/#{plan.id}/history")

      assert has_element?(history, "span", "Concluído antes do fim")
    end
  end
end
