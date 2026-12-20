defmodule QuizProjectWeb.PlansLive.ViewState do
  @moduledoc "Cálculo dos assigns da linha do tempo, comum à visualização e ao editor."

  import Phoenix.Component, only: [assign: 2]

  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.Tree

  def put_timeline(socket) do
    nodes = socket.assigns.nodes
    view = socket.assigns.view
    %{steps: steps, total_ms: total} = Flatten.run(nodes)

    assign(socket,
      steps: steps,
      total_ms: total,
      segments: Flatten.segments(steps, view),
      spans: Flatten.spans(nodes),
      timer_count: Tree.timer_count(nodes),
      block_count: Tree.block_count(nodes),
      step_count: length(steps)
    )
  end

  @doc "Frase sobre o cronômetro selecionado (ocorrências e tempo somado)."
  def selection_note(nil, _nodes, _steps), do: nil

  def selection_note(id, nodes, steps) do
    case Tree.find(nodes, id) do
      %{"kind" => "timer", "name" => name} ->
        mine = Enum.filter(steps, &(&1.node_id == id))
        total = Enum.sum_by(mine, & &1.duration_ms)

        count = length(mine)
        word = if count == 1, do: "ocorrência", else: "ocorrências"
        "#{name} selecionado: #{count} #{word} · #{QuizProject.Plans.Duration.short(total)}"

      _ ->
        nil
    end
  end
end
