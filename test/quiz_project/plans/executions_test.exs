defmodule QuizProject.Plans.ExecutionsTest do
  use QuizProject.DataCase, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Clocks
  alias QuizProject.Clocks.History
  alias QuizProject.Plans
  alias QuizProject.Plans.Executions
  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.Run

  @owner "user:execucoes"
  @t0 ~U[2026-12-20 21:02:10.000000Z]

  defp plan! do
    {:ok, plan} = Plans.create_plan(@owner, %{name: "Treino", tree: warmup_tree()})
    plan
  end

  defp total(plan), do: Flatten.run(plan.tree).total_ms

  defp new_run(plan) do
    {:ok, snapshot} = Run.start_over(plan, total(plan))
    snapshot.id
  end

  defp at(seconds), do: DateTime.add(@t0, seconds, :second)

  defp execution(plan, clock_id) do
    session = History.last_session(clock_id)
    {:ok, entry} = Executions.get(plan.id, session.id)
    entry
  end

  describe "uma execução completa, com pausa e pulo" do
    setup do
      plan = plan!()
      id = new_run(plan)

      {:ok, _} = Clocks.play(id, now: at(0))
      {:ok, _} = Clocks.pause(id, now: at(4))
      {:ok, _} = Clocks.play(id, now: at(10))
      # Na 2ª volta, 5s dentro do Foco, pula direto para o Alongamento (pos 40s).
      {:ok, _} = Clocks.seek(id, 40_000, now: at(36))
      # O app só é aberto bem depois do fim (at(56)).
      {:ok, %{status: :finished}} = Clocks.snapshot(id, now: at(500))

      %{plan: plan, entry: execution(plan, id)}
    end

    test "a sessão guarda o plano e as etapas da hora e fecha no instante do fim", %{
      plan: plan,
      entry: %{session: session}
    } do
      assert session.plan_id == plan.id
      assert session.name == "Treino"
      assert session.outcome == :completed
      assert session.started_at == at(0)
      assert session.ended_at == at(56)
      assert length(session.steps) == 6
    end

    test "tempo real por etapa, hora de início e situação", %{entry: %{report: report}} do
      by_name = fn name, path ->
        Enum.find(report.steps, &(&1.name == name and &1.path == path))
      end

      assert %{real_ms: 10_000, status: :complete, started_at: s0} = by_name.("Aquecimento", nil)
      assert s0 == at(0)

      # A pausa de 6s empurra o resto: o Foco da 1ª volta começa em +16s.
      assert %{real_ms: 10_000, status: :complete, started_at: s1} =
               by_name.("Foco", "Circuito · volta 1 de 2")

      assert s1 == at(16)

      assert %{real_ms: 5_000, status: :partial, diff_ms: -5_000, pct: 50, started_at: s2} =
               by_name.("Foco", "Circuito · volta 2 de 2")

      assert s2 == at(31)

      assert %{real_ms: 0, status: :skipped, diff_ms: -5_000, started_at: nil} =
               by_name.("Descanso", "Circuito · volta 2 de 2")

      assert %{real_ms: 20_000, status: :complete, started_at: s5} = by_name.("Alongamento", nil)
      assert s5 == at(36)
    end

    test "totais, pausas e etapas puladas", %{entry: %{report: report}} do
      assert report.active_ms == 50_000
      assert report.planned_ms == 60_000
      assert report.wall_ms == 56_000
      assert report.paused_ms == 6_000
      assert [%{at: pause_at, pos_ms: 4_000, ms: 6_000}] = report.pauses
      assert pause_at == at(4)
      assert report.step_count == 6
      assert report.executed_count == 5
      assert report.skipped_count == 1
    end

    test "textos de resumo", %{entry: %{report: report}} do
      assert Executions.summary(report) == "0:50 ativos · 1 pausa · 1 etapa pulada"
      assert Executions.extra(report) == "1 pausa · 1 etapa pulada"
    end
  end

  describe "execução parada" do
    test "o que ficou depois do ponto de parada não foi alcançado, não pulado" do
      plan = plan!()
      id = new_run(plan)

      {:ok, _} = Clocks.play(id, now: at(0))
      {:ok, _} = Clocks.reset(id, now: at(15))

      %{session: session, report: report} = execution(plan, id)

      assert session.outcome == :stopped
      assert session.elapsed_ms == 15_000
      assert report.active_ms == 15_000

      statuses = Enum.map(report.steps, & &1.status)

      assert statuses == [
               :complete,
               :partial,
               :not_reached,
               :not_reached,
               :not_reached,
               :not_reached
             ]

      assert report.skipped_count == 0
      assert Executions.extra(report) == "sem pausas"
    end

    test "parar com o contador pausado fecha a pausa na hora da parada" do
      plan = plan!()
      id = new_run(plan)

      {:ok, _} = Clocks.play(id, now: at(0))
      {:ok, _} = Clocks.pause(id, now: at(3))
      {:ok, _} = Clocks.reset(id, now: at(20))

      assert %{report: %{active_ms: 3_000, pauses: [%{ms: 17_000}]}} = execution(plan, id)
    end
  end

  describe "voltar atrás" do
    test "revisitar uma etapa soma o tempo e conta a etapa como feita" do
      plan = plan!()
      id = new_run(plan)

      {:ok, _} = Clocks.play(id, now: at(0))
      # 12s corridos (Aquecimento inteiro e 2s do Foco), volta para o começo.
      {:ok, _} = Clocks.seek(id, 0, now: at(12))
      {:ok, _} = Clocks.reset(id, now: at(14))

      %{report: report} = execution(plan, id)
      [warmup, focus | _] = report.steps

      assert warmup.real_ms == 12_000 and warmup.status == :complete
      assert focus.real_ms == 2_000 and focus.status == :partial
      assert report.skipped_count == 0
    end
  end

  describe "só execuções de plano guardam eventos" do
    test "o cronômetro simples fica só com o resumo" do
      {:ok, clock} = Clocks.create_clock("user:simples", %{mode: :countdown, duration_ms: 5_000})
      {:ok, _} = Clocks.play(clock.id, now: at(0))
      {:ok, _} = Clocks.pause(clock.id, now: at(1))

      session = History.last_session(clock.id)
      assert session.plan_id == nil
      assert History.events_by_session([session.id]) == %{}
      assert Executions.latest_for_clock(clock.id) == nil
    end
  end

  describe "get/2" do
    test "execução em andamento, de outro plano ou inexistente não abre" do
      plan = plan!()
      other = plan!()
      id = new_run(plan)
      {:ok, _} = Clocks.play(id, now: at(0))
      session = History.last_session(id)

      assert session.outcome == :in_progress
      assert {:error, :not_found} = Executions.get(plan.id, session.id)

      {:ok, _} = Clocks.reset(id, now: at(2))
      assert {:ok, _} = Executions.get(plan.id, session.id)
      assert {:error, :not_found} = Executions.get(other.id, session.id)
      assert {:error, :not_found} = Executions.get(plan.id, Ecto.UUID.generate())
    end

    test "latest_for_clock devolve a execução mais recente com relatório" do
      plan = plan!()
      id = new_run(plan)
      {:ok, _} = Clocks.play(id, now: at(0))
      {:ok, _} = Clocks.reset(id, now: at(7))

      assert %{session: %{outcome: :stopped}, report: %{active_ms: 7_000}} =
               Executions.latest_for_clock(id)
    end
  end

  describe "list_page/2" do
    defp stopped_run(plan, started_at) do
      id = new_run(plan)
      {:ok, _} = Clocks.play(id, now: started_at)
      {:ok, _} = Clocks.reset(id, now: DateTime.add(started_at, 5, :second))
      id
    end

    test "agrupa por dia de Brasília, do mais recente ao mais antigo" do
      plan = plan!()
      # 21:02 UTC é 18:02 em Brasília; 01:00 UTC do dia 21 ainda é dia 20 lá.
      stopped_run(plan, ~U[2026-12-20 21:02:10.000000Z])
      stopped_run(plan, ~U[2026-12-21 01:00:00.000000Z])
      stopped_run(plan, ~U[2026-12-19 10:30:00.000000Z])

      stopped_run(
        Plans.create_plan(@owner, %{name: "Outro", tree: warmup_tree()}) |> elem(1),
        ~U[2026-12-20 12:00:00.000000Z]
      )

      {days, more?, _cursor} = Executions.list_page(plan.id, nil)

      assert Enum.map(days, & &1.id) == ["2026-12-20", "2026-12-19"]
      assert [2, 1] = Enum.map(days, &length(&1.entries))
      assert more? == false
      assert Executions.count(plan.id) == 3
    end

    test "a página sempre termina no fim de um dia e o cursor segue dali" do
      plan = plan!()
      stopped_run(plan, ~U[2026-12-20 12:00:00.000000Z])
      stopped_run(plan, ~U[2026-12-20 15:00:00.000000Z])
      stopped_run(plan, ~U[2026-12-20 18:00:00.000000Z])
      stopped_run(plan, ~U[2026-12-19 18:00:00.000000Z])

      # Limite 1 traria só a execução das 18:00; o dia inteiro vem junto.
      page = History.plan_sessions_page(plan.id, nil, 1)
      assert length(page) == 3

      older = History.plan_sessions_page(plan.id, List.last(page).started_at, 1)
      assert [%{started_at: ~U[2026-12-19 18:00:00.000000Z]}] = older
      refute History.plan_sessions_before?(plan.id, List.last(older).started_at)
    end

    test "execução em andamento aparece sem relatório" do
      plan = plan!()
      id = new_run(plan)
      {:ok, _} = Clocks.play(id, now: at(0))

      {[%{entries: [entry]}], _more?, _cursor} = Executions.list_page(plan.id, nil)
      assert entry.session.outcome == :in_progress
      assert entry.report == nil
    end

    test "sem execuções" do
      assert {[], false, nil} = Executions.list_page(plan!().id, nil)
    end
  end
end
