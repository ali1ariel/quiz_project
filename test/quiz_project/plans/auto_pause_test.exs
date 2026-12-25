defmodule QuizProject.Plans.AutoPauseTest do
  @moduledoc """
  Pausa automática ao fim de um cronômetro (`pause_at_end`) numa execução de
  plano: quem decide onde parar é `QuizProject.Plans.Run`, e a parada acontece
  no ponto marcado mesmo que ninguém esteja olhando.
  """
  use QuizProject.DataCase, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Clocks
  alias QuizProject.Clocks.History
  alias QuizProject.Plans
  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.Run
  alias QuizProject.Plans.Tree

  @owner "user:pausa-automatica"
  @t0 ~U[2026-12-22 08:00:00.000000Z]

  # Aquecimento 10s, Circuito ×2 (Foco 10s, Descanso 5s) e Alongamento 20s:
  # 6 etapas, 60s. Os fins de Descanso são 25s e 40s.
  defp plan!(marked) do
    tree = Enum.reduce(marked, warmup_tree(), &Tree.put_field(&2, &1, "pause_at_end", true))
    {:ok, plan} = Plans.create_plan(@owner, %{name: "Treino", tree: tree})
    plan
  end

  defp new_run(plan) do
    {:ok, snapshot} = Run.start_over(plan, Flatten.run(plan.tree).total_ms)
    snapshot.id
  end

  defp at(seconds), do: DateTime.add(@t0, seconds, :second)

  test "a marca sobrevive ao salvar: o plano guarda `pause_at_end` do cronômetro" do
    plan = plan!(["aquec"])

    assert Tree.find(plan.tree, "aquec")["pause_at_end"] == true
    refute Map.has_key?(Tree.find(plan.tree, "foco"), "pause_at_end")
  end

  test "sem nenhuma marca, a execução corre até o fim como antes" do
    id = plan!([]) |> new_run()

    {:ok, _} = Run.play(id, now: at(0))

    assert {:ok, %{status: :running, elapsed_ms: 30_000}} = Clocks.snapshot(id, now: at(30))
    assert {:ok, %{status: :finished}} = Clocks.snapshot(id, now: at(60))
  end

  test "parada no fim do cronômetro marcado, ainda que o app só seja aberto depois" do
    id = plan!(["aquec"]) |> new_run()

    {:ok, running} = Run.play(id, now: at(0))
    assert running.status == :running

    # Lido 20s depois do ponto de parada: o decorrido fica nos 10s, não nos 30s.
    assert {:ok, snapshot} = Clocks.snapshot(id, now: at(30))
    assert snapshot.status == :paused
    assert snapshot.elapsed_ms == 10_000
    assert snapshot.remaining_ms == 50_000

    # E continua parado ali, por mais que o relógio ande.
    assert {:ok, %{status: :paused, elapsed_ms: 10_000}} = Clocks.snapshot(id, now: at(90))
  end

  test "o play seguinte retoma dali e arma a próxima parada" do
    id = plan!(["aquec", "descanso"]) |> new_run()

    {:ok, _} = Run.play(id, now: at(0))
    {:ok, %{status: :paused, elapsed_ms: 10_000}} = Clocks.snapshot(id, now: at(30))

    # Retomado aos 30s de relógio, corre do ponto da parada (10s de plano).
    {:ok, resumed} = Run.play(id, now: at(30))
    assert resumed.status == :running
    assert resumed.elapsed_ms == 10_000

    # Próxima parada: fim do 1º Descanso, aos 25s de plano (15s depois).
    assert {:ok, %{status: :running, elapsed_ms: 20_000}} = Clocks.snapshot(id, now: at(40))
    assert {:ok, %{status: :paused, elapsed_ms: 25_000}} = Clocks.snapshot(id, now: at(50))

    # E a parada seguinte é o 2º Descanso, aos 40s.
    {:ok, _} = Run.play(id, now: at(50))
    assert {:ok, %{status: :paused, elapsed_ms: 40_000}} = Clocks.snapshot(id, now: at(80))
  end

  test "pular rearma: a parada passa a ser a do trecho novo" do
    id = plan!(["descanso"]) |> new_run()

    {:ok, _} = Run.play(id, now: at(0))
    # Pula para 30s (2º Foco), passando por cima da parada dos 25s.
    {:ok, %{status: :running, elapsed_ms: 30_000}} = Run.seek(id, 30_000, now: at(5))

    assert {:ok, %{status: :running}} = Clocks.snapshot(id, now: at(10))
    assert {:ok, %{status: :paused, elapsed_ms: 40_000}} = Clocks.snapshot(id, now: at(30))
  end

  test "pausar à mão antes do ponto não perde a marca" do
    id = plan!(["aquec"]) |> new_run()

    {:ok, _} = Run.play(id, now: at(0))
    {:ok, %{status: :paused, elapsed_ms: 4_000}} = Clocks.pause(id, now: at(4))

    # Retomado por fora de `Run.play/1` (o botão da barra de navegação passa
    # por lá, mas a marca já está no contador de qualquer forma).
    {:ok, _} = Clocks.play(id, now: at(10))
    assert {:ok, %{status: :paused, elapsed_ms: 10_000}} = Clocks.snapshot(id, now: at(30))
  end

  test "concluir enquanto está parado fecha no ponto da parada" do
    id = plan!(["aquec"]) |> new_run()

    {:ok, _} = Run.play(id, now: at(0))
    assert {:ok, %{status: :finished, elapsed_ms: 10_000}} = Clocks.conclude(id, now: at(30))

    session = History.last_session(id)
    assert session.outcome == :concluded
    assert session.elapsed_ms == 10_000
  end

  test "o histórico grava a pausa na hora em que ela aconteceu" do
    plan = plan!(["aquec"])
    id = new_run(plan)

    {:ok, _} = Run.play(id, now: at(0))
    {:ok, _} = Clocks.snapshot(id, now: at(30))
    {:ok, _} = Run.play(id, now: at(30))

    session = History.last_session(id)
    events = session.id |> List.wrap() |> History.events_by_session() |> Map.fetch!(session.id)

    assert Enum.map(events, &{&1.type, &1.elapsed_ms, &1.at}) == [
             {:play, 0, at(0)},
             {:pause, 10_000, at(10)},
             {:play, 10_000, at(30)}
           ]
  end

  describe "escolha durante a execução" do
    test "desligar a parada rodando segue direto, sem mexer no plano nem no histórico" do
      plan = plan!(["aquec"])
      id = new_run(plan)

      {:ok, _} = Run.play(id, now: at(0))
      {:ok, %{status: :running, elapsed_ms: 4_000}} = Run.set_pause(id, 0, false, now: at(4))

      assert {:ok, %{status: :running, elapsed_ms: 30_000}} = Clocks.snapshot(id, now: at(30))
      assert Tree.find(elem(Plans.get_plan(plan.id), 1).tree, "aquec")["pause_at_end"]

      events = History.events_by_session([History.last_session(id).id]) |> Map.values()
      assert [[%{type: :play}]] = events
    end

    test "ligar numa etapa sem marca para só naquela ocorrência" do
      id = plan!([]) |> new_run()

      {:ok, _} = Run.play(id, now: at(0))
      {:ok, _} = Run.set_pause(id, 0, true, now: at(1))

      assert {:ok, %{status: :paused, elapsed_ms: 10_000}} = Clocks.snapshot(id, now: at(30))
      {:ok, _} = Run.play(id, now: at(30))
      assert {:ok, %{status: :running}} = Clocks.snapshot(id, now: at(60))
    end

    test "zerar a execução esquece as escolhas" do
      id = plan!([]) |> new_run()

      {:ok, _} = Run.set_pause(id, 0, true, now: at(0))
      {:ok, snapshot} = Clocks.reset(id, now: at(1))

      assert snapshot.pause_overrides == %{}
    end
  end
end
