defmodule QuizProject.Plans.FlattenTest do
  use ExUnit.Case, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.Tree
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

  test "alerta: o nível mais alto que termina na etapa; só o último vira fim de plano", %{
    flat: flat
  } do
    alerts = Enum.map(flat.steps, & &1.alert)

    # Foco não fecha nada; Pausa fecha Tabata e a volta da Série (a Série, mais
    # externa, vence); Descanso fecha o plano.
    assert Enum.take(alerts, 4) == ["timer", "block_1", "timer", "block_1"]
    assert Enum.at(alerts, 9) == "block_1"
    assert List.last(alerts) == "plan"
    assert Enum.count(alerts, &(&1 == "block_1")) == 5
  end

  test "alert_sound: o som do item que fechou, nil quando não há escolha", %{flat: _flat} do
    tree =
      hiit_tree()
      |> Tree.put_field("pausa", "sound", "bell")
      |> Tree.put_field("serie", "sound", "happy-bells")

    sounds = tree |> Flatten.run() |> Map.fetch!(:steps) |> Enum.map(&{&1.alert, &1.alert_sound})

    # Foco: sem som (padrão); Pausa fecha Tabata e a volta da Série, mais externa,
    # que tem o som dela; Descanso fecha o plano (som vem do plano).
    assert Enum.take(sounds, 4) == [
             {"timer", nil},
             {"block_1", "happy-bells"},
             {"timer", nil},
             {"block_1", "happy-bells"}
           ]

    assert List.last(sounds) == {"plan", nil}

    # Sem fechar bloco nenhum, o som do cronômetro vale.
    solo = [
      Tree.new_timer(%{"id" => "a", "duration_ms" => 1_000, "sound" => "bell"}),
      Tree.new_timer(%{"id" => "b", "duration_ms" => 1_000})
    ]

    assert [{"timer", "bell"}, {"plan", nil}] ==
             solo |> Flatten.run() |> Map.fetch!(:steps) |> Enum.map(&{&1.alert, &1.alert_sound})
  end

  test "a etapa informa se a contagem dos 3 últimos segundos está silenciada" do
    tree = Tree.put_field(hiit_tree(), "foco", "mute_countdown", true)
    steps = tree |> Flatten.run() |> Map.fetch!(:steps)

    assert Enum.at(steps, 0).mute_countdown
    refute Enum.at(steps, 1).mute_countdown
  end

  test "a etapa informa se pausa ao terminar" do
    tree = Tree.put_field(hiit_tree(), "pausa", "pause_at_end", true)
    steps = tree |> Flatten.run() |> Map.fetch!(:steps)

    refute Enum.at(steps, 0).pause_at_end
    assert Enum.at(steps, 1).pause_at_end
    # Vale para todas as voltas do bloco, não só a primeira.
    assert Enum.count(steps, & &1.pause_at_end) == 5
  end

  test "alerta: bloco aninhado que fecha sozinho usa a profundidade dele" do
    inner =
      QuizProject.Plans.Tree.new_block(%{
        "id" => "inner",
        "name" => "Interno",
        "repeat" => 2,
        "children" => [
          QuizProject.Plans.Tree.new_timer(%{"id" => "t", "name" => "T", "duration_ms" => 1_000})
        ]
      })

    outer =
      QuizProject.Plans.Tree.new_block(%{
        "id" => "outer",
        "name" => "Externo",
        "children" => [inner]
      })

    tail = QuizProject.Plans.Tree.new_timer(%{"id" => "z", "name" => "Z", "duration_ms" => 1_000})

    # volta 1 do interno fecha o interno (nível 2); a volta 2 fecha o externo (nível 1).
    assert Enum.map(Flatten.run([outer, tail]).steps, & &1.alert) ==
             ["block_2", "block_1", "plan"]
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
