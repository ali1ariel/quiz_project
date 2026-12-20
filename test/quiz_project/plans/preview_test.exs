defmodule QuizProject.Plans.PreviewTest do
  use ExUnit.Case, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Plans.Preview
  alias QuizProject.Plans.Tree

  test "segmentos seguem a ordem de execução, uma por etapa" do
    %{segments: segments} = Preview.build(hiit_tree())

    # Série ×5 de (Foco, Pausa) + Descanso
    assert length(segments) == 11

    assert Enum.take(segments, 2) == [
             %{color: "blue", duration_ms: 40_000},
             %{color: "green", duration_ms: 20_000}
           ]
  end

  test "linhas descem pela árvore com a profundidade e param em seis" do
    %{rows: rows} = Preview.build(hiit_tree())

    assert [
             %{kind: :block, name: "Série", depth: 0, repeat: 5},
             %{kind: :block, name: "Tabata", depth: 1},
             %{kind: :timer, name: "Foco", depth: 2, duration_ms: 40_000},
             %{kind: :timer, name: "Pausa", depth: 2},
             %{kind: :timer, name: "Descanso", depth: 0}
           ] = rows

    many = for n <- 1..10, do: Tree.new_timer(%{"name" => "T#{n}"})
    assert length(Preview.build(many).rows) == 6
  end

  test "plano grande junta etapas vizinhas de mesma cor" do
    block =
      Tree.new_block(%{"repeat" => 50, "children" => [Tree.new_timer(%{"duration_ms" => 1_000})]})

    assert %{segments: [%{color: "blue", duration_ms: 50_000}]} = Preview.build([block])
  end

  test "árvore vazia dá miniatura vazia" do
    assert Preview.build([]) == %{segments: [], rows: []}
  end
end
