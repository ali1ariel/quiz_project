defmodule QuizProject.Plans.Preview do
  @moduledoc """
  Miniatura de um plano para a listagem: a barra de segmentos (um por etapa,
  na ordem de execução) e as primeiras linhas da árvore.
  """

  alias QuizProject.Plans.Flatten

  @max_rows 6
  # Acima disso, etapas vizinhas de mesma cor viram um segmento só: a barra tem
  # poucas centenas de pixels e um plano chega a 500 etapas.
  @merge_above 40

  def build(tree) do
    %{steps: steps} = Flatten.run(tree)
    %{segments: segments(steps), rows: tree |> rows(0) |> Enum.take(@max_rows)}
  end

  defp segments(steps) when length(steps) > @merge_above do
    steps
    |> Enum.chunk_by(& &1.color)
    |> Enum.map(fn [first | _] = chunk ->
      %{color: first.color, duration_ms: Enum.sum_by(chunk, & &1.duration_ms)}
    end)
  end

  defp segments(steps), do: Enum.map(steps, &%{color: &1.color, duration_ms: &1.duration_ms})

  defp rows(nodes, depth) do
    Enum.flat_map(nodes, fn
      %{"kind" => "timer"} = timer ->
        [
          %{
            kind: :timer,
            depth: depth,
            name: timer["name"],
            color: timer["color"],
            duration_ms: timer["duration_ms"]
          }
        ]

      %{"kind" => "block"} = block ->
        row = %{
          kind: :block,
          depth: depth,
          name: block["name"],
          color: block["color"],
          repeat: block["repeat"]
        }

        [row | rows(block["children"], depth + 1)]
    end)
  end
end
