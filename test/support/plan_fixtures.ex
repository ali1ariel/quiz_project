defmodule QuizProject.PlanFixtures do
  @moduledoc "Árvore do exemplo HIIT: Série ×5 > Tabata (Foco 40s, Pausa 20s) + Descanso 2min."

  alias QuizProject.Plans.Tree

  def hiit_tree do
    foco =
      Tree.new_timer(%{
        "id" => "foco",
        "name" => "Foco",
        "color" => "blue",
        "duration_ms" => 40_000
      })

    pausa =
      Tree.new_timer(%{
        "id" => "pausa",
        "name" => "Pausa",
        "color" => "green",
        "duration_ms" => 20_000
      })

    tabata =
      Tree.new_block(%{
        "id" => "tabata",
        "name" => "Tabata",
        "color" => "amber",
        "children" => [foco, pausa]
      })

    serie =
      Tree.new_block(%{
        "id" => "serie",
        "name" => "Série",
        "color" => "slate",
        "repeat" => 5,
        "children" => [tabata]
      })

    descanso =
      Tree.new_timer(%{
        "id" => "descanso",
        "name" => "Descanso",
        "color" => "gray",
        "duration_ms" => 120_000
      })

    [serie, descanso]
  end

  @doc """
  Árvore curta para testes de histórico: Aquecimento 10s, Circuito ×2 (Foco 10s,
  Descanso 5s) e Alongamento 20s. São 6 etapas e 60s no total.
  """
  def warmup_tree do
    foco =
      Tree.new_timer(%{
        "id" => "foco",
        "name" => "Foco",
        "color" => "blue",
        "duration_ms" => 10_000
      })

    descanso =
      Tree.new_timer(%{
        "id" => "descanso",
        "name" => "Descanso",
        "color" => "gray",
        "duration_ms" => 5_000
      })

    circuito =
      Tree.new_block(%{
        "id" => "circuito",
        "name" => "Circuito",
        "color" => "slate",
        "repeat" => 2,
        "children" => [foco, descanso]
      })

    [
      Tree.new_timer(%{
        "id" => "aquec",
        "name" => "Aquecimento",
        "color" => "amber",
        "duration_ms" => 10_000
      }),
      circuito,
      Tree.new_timer(%{
        "id" => "along",
        "name" => "Alongamento",
        "color" => "green",
        "duration_ms" => 20_000
      })
    ]
  end
end
