defmodule QuizProject.Plans.FlattenTest do
  use ExUnit.Case, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.TimelineViews

  setup do
    {:ok, flat: Flatten.run(hiit_tree())}
  end

  test "11 etapas na ordem de execução, com início acumulado", %{flat: flat} do
    assert flat.total_ms == 420_000
    assert length(flat.steps) == 11

    assert Enum.map(Enum.take(flat.steps, 4), & &1.name) == ["Foco", "Pausa", "Foco", "Pausa"]
    assert Enum.map(Enum.take(flat.steps, 3), & &1.starts_at_ms) == [0, 40_000, 60_000]

    descanso = List.last(flat.steps)
    assert descanso.name == "Descanso"
    assert descanso.starts_at_ms == 300_000
    assert descanso.path == []
  end

  test "cada etapa leva o caminho de blocos com a repetição corrente", %{flat: flat} do
    third = Enum.at(flat.steps, 4)

    assert [%{name: "Série", iteration: 3, repeat: 5}, %{name: "Tabata", iteration: 1, repeat: 1}] =
             third.path
  end

  test "visão por atividades: um segmento por cronômetro, na cor dele", %{flat: flat} do
    segments = Flatten.segments(flat.steps, TimelineViews.fetch(:by_activity))

    assert length(segments) == 11
    assert Enum.map(Enum.take(segments, 2), & &1.color) == ["blue", "green"]
    refute Enum.any?(segments, & &1.tinted?)
  end

  test "visão por conjunto: uma faixa por repetição do bloco mais interno", %{flat: flat} do
    segments = Flatten.segments(flat.steps, TimelineViews.fetch(:by_set))

    assert Enum.map(segments, & &1.label) ==
             ["Tabata 1", "Tabata 2", "Tabata 3", "Tabata 4", "Tabata 5", "Descanso"]

    assert Enum.map(segments, & &1.duration_ms) == [
             60_000,
             60_000,
             60_000,
             60_000,
             60_000,
             120_000
           ]

    assert Enum.all?(segments, & &1.tinted?)
    assert hd(segments).color == "amber"
    assert List.last(segments).color == "gray"
  end

  test "segmentos listam os nós envolvidos, para destacar a seleção", %{flat: flat} do
    [first | _] = Flatten.segments(flat.steps, TimelineViews.fetch(:by_set))

    assert Enum.sort(first.node_ids) == Enum.sort(["foco", "pausa", "tabata", "serie"])
  end

  test "spans cobrem só a raiz, com repetição e duração" do
    assert [
             %{name: "Série", repeat: 5, start_ms: 0, duration_ms: 300_000},
             %{name: "Descanso", repeat: 1, start_ms: 300_000, duration_ms: 120_000}
           ] = Flatten.spans(hiit_tree())
  end

  test "plano vazio não gera etapas" do
    assert %{steps: [], total_ms: 0} = Flatten.run([])
  end

  test "TimelineViews resolve a chave de texto sem criar átomo e cai no padrão" do
    assert TimelineViews.fetch("by_set").label == "Por conjunto"
    assert TimelineViews.fetch("nao_existe") == nil
    assert TimelineViews.fetch_or_default("nao_existe").key == :by_activity
  end
end
