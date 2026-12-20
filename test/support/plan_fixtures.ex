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
end
