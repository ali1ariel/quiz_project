defmodule QuizProject.Plans.Flatten do
  @moduledoc """
  Achata a árvore em etapas na ordem de execução. A mesma função alimenta a
  linha do tempo do editor e, depois, a execução: o que se vê na barra é o
  que vai tocar.
  """

  alias QuizProject.Plans.Sounds
  alias QuizProject.Plans.Tree

  @doc """
  Etapas em ordem. Cada etapa traz o cronômetro e o caminho de blocos
  (`path`, do mais externo ao mais interno, com a repetição corrente).
  """
  def run(nodes) do
    {reversed, total} = walk(nodes, [], [], 0)

    steps =
      reversed
      |> Enum.reverse()
      |> Enum.with_index()
      |> Enum.map(fn {step, index} -> Map.put(step, :index, index) end)
      |> put_alerts()

    %{steps: steps, total_ms: total}
  end

  # Cada etapa ganha `alert`: a posição de som (`QuizProject.Plans.Sounds`) do
  # nível mais alto que termina nela. Fim de plano vence fim de bloco, e o bloco
  # mais externo vence o mais interno; cada volta de um bloco repetido conta
  # como um fim de bloco. Sem nada além dela, sobra o cronômetro.
  defp put_alerts(steps) do
    nexts = Enum.drop(steps, 1) ++ [nil]

    Enum.zip_with(steps, nexts, fn step, next ->
      slot = alert(step, next)
      step |> Map.put(:alert, slot) |> Map.put(:alert_sound, alert_sound(step, slot))
    end)
  end

  # Som escolhido no item que fechou (nil = padrão da posição; o fim do plano
  # vem do plano, ver `QuizProject.Plans.Sounds.for_step/2`).
  defp alert_sound(step, "timer"), do: step.sound
  defp alert_sound(_step, "plan"), do: nil

  defp alert_sound(step, "block_" <> depth),
    do: step.path |> Enum.at(String.to_integer(depth) - 1) |> Map.fetch!(:sound)

  defp alert(_step, nil), do: "plan"

  defp alert(%{path: path}, %{path: next_path}) do
    keys = Enum.map(path, &{&1.id, &1.iteration})
    next_keys = Enum.map(next_path, &{&1.id, &1.iteration})

    # Quantos blocos (do mais externo) continuam abertos na próxima etapa.
    open = keys |> Enum.zip(next_keys) |> Enum.take_while(fn {a, b} -> a == b end) |> length()

    if open < length(keys), do: Sounds.block_slot(open + 1), else: "timer"
  end

  defp walk(nodes, path, acc, offset) do
    Enum.reduce(nodes, {acc, offset}, fn
      %{"kind" => "timer"} = node, {steps, at} ->
        step = %{
          node_id: node["id"],
          name: node["name"],
          description: node["description"],
          color: node["color"],
          duration_ms: node["duration_ms"],
          sound: node["sound"],
          mute_countdown: node["mute_countdown"] == true,
          pause_at_end: node["pause_at_end"] == true,
          starts_at_ms: at,
          path: path
        }

        {[step | steps], at + node["duration_ms"]}

      %{"kind" => "block"} = block, state ->
        Enum.reduce(1..block["repeat"]//1, state, fn iteration, {steps, at} ->
          instance = %{
            id: block["id"],
            name: block["name"],
            color: block["color"],
            sound: block["sound"],
            repeat: block["repeat"],
            iteration: iteration
          }

          walk(block["children"], path ++ [instance], steps, at)
        end)
    end)
  end

  @doc "Faixa de cada nó da raiz (para os colchetes sob a barra)."
  def spans(nodes) do
    {spans, _} =
      Enum.map_reduce(nodes, 0, fn node, at ->
        duration = Tree.duration_ms([node])

        span = %{
          node_id: node["id"],
          kind: node["kind"],
          name: node["name"],
          color: node["color"],
          repeat: if(node["kind"] == "block", do: node["repeat"], else: 1),
          start_ms: at,
          duration_ms: duration
        }

        {span, at + duration}
      end)

    spans
  end

  @doc "Segmentos da barra para uma visão de `QuizProject.Plans.TimelineViews`."
  def segments(steps, %{segment: :timer} = view) do
    Enum.map(steps, &segment_from_steps([&1], view))
  end

  def segments(steps, %{segment: :innermost_block} = view) do
    steps
    |> Enum.chunk_by(&instance_key/1)
    |> Enum.flat_map(fn
      [%{path: []} | _] = chunk -> Enum.map(chunk, &segment_from_steps([&1], view))
      chunk -> [segment_from_steps(chunk, view)]
    end)
  end

  defp instance_key(%{path: path}), do: Enum.map(path, &{&1.id, &1.iteration})

  defp segment_from_steps([first | _] = chunk, view) do
    innermost = List.last(first.path)

    {label, color} =
      cond do
        view.segment == :innermost_block and innermost != nil ->
          {block_label(first.path),
           if(view.color_from == :block, do: innermost.color, else: first.color)}

        true ->
          {first.name, first.color}
      end

    %{
      label: label,
      color: color,
      start_ms: first.starts_at_ms,
      duration_ms: Enum.sum_by(chunk, & &1.duration_ms),
      node_ids:
        chunk |> Enum.flat_map(&[&1.node_id | Enum.map(&1.path, fn i -> i.id end)]) |> Enum.uniq(),
      tinted?: view.color_from == :block
    }
  end

  # "Tabata 3": usa o índice da repetição do bloco mais interno que de fato repete.
  defp block_label(path) do
    innermost = List.last(path)

    case path |> Enum.reverse() |> Enum.find(&(&1.repeat > 1)) do
      nil -> innermost.name
      instance -> "#{innermost.name} #{instance.iteration}"
    end
  end
end
