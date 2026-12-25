defmodule QuizProject.Plans.Progress do
  @moduledoc """
  Posição de uma execução dentro das etapas de `QuizProject.Plans.Flatten`.
  O relógio guarda só o decorrido do plano; aqui esse número vira etapa
  atual, tempo restante da etapa e destinos de pular/voltar.
  """

  @doc """
  Etapa em andamento em `elapsed_ms`, com `step_elapsed` e `step_remaining`.
  `nil` quando o decorrido alcançou o fim do plano.
  """
  def locate(steps, elapsed_ms) do
    case Enum.find(steps, &(elapsed_ms < &1.starts_at_ms + &1.duration_ms)) do
      nil ->
        nil

      step ->
        step_elapsed = max(0, elapsed_ms - step.starts_at_ms)

        %{
          index: step.index,
          step: step,
          step_elapsed: step_elapsed,
          step_remaining: step.duration_ms - step_elapsed
        }
    end
  end

  @doc "Início da etapa `index`, ou o total do plano se não existe (fim)."
  def start_of(steps, index) do
    case Enum.at(steps, index) do
      nil -> total(steps)
      step -> step.starts_at_ms
    end
  end

  @doc "Destino de \"próxima\": início da etapa seguinte (ou o fim do plano)."
  def next_target(steps, elapsed_ms) do
    case locate(steps, elapsed_ms) do
      nil -> total(steps)
      %{step: step} -> step.starts_at_ms + step.duration_ms
    end
  end

  @doc """
  Destino de \"anterior\": passados `restart_after_ms` na etapa, volta ao
  começo dela; antes disso, ao começo da etapa anterior.
  """
  def previous_target(steps, elapsed_ms, restart_after_ms \\ 3_000) do
    case locate(steps, elapsed_ms) do
      nil -> 0
      %{step_elapsed: spent, step: step} when spent > restart_after_ms -> step.starts_at_ms
      %{index: 0} -> 0
      %{index: index} -> start_of(steps, index - 1)
    end
  end

  @doc """
  Etapas com as escolhas da execução por cima do plano: `overrides` é
  `%{"índice" => boolean}` e só troca o `pause_at_end` das etapas citadas.
  """
  def apply_pause_overrides(steps, overrides) do
    Enum.map(steps, fn step ->
      case Map.fetch(overrides, Integer.to_string(step.index)) do
        {:ok, pause?} -> %{step | pause_at_end: pause?}
        :error -> step
      end
    end)
  end

  @doc """
  Fim da primeira etapa com pausa automática (`pause_at_end`) depois de
  `elapsed_ms`, ou `nil` se daqui até o fim do plano não há nenhuma. É o ponto
  em que a execução para sozinha e espera o play (ver `QuizProject.Plans.Run`).

  O fim da última etapa fica de fora: ali o plano acaba, e acabar não é pausar.
  """
  def next_pause(steps, elapsed_ms) do
    total = total(steps)

    Enum.find_value(steps, fn step ->
      at = step.starts_at_ms + step.duration_ms
      if step.pause_at_end and at > elapsed_ms and at < total, do: at
    end)
  end

  @doc """
  O decorrido está exatamente no fim de uma etapa com pausa automática? Com o
  contador pausado, é o que distingue a parada automática de uma pausa à mão.
  O fim do plano fica de fora, como em `next_pause/2`.
  """
  def at_auto_pause?(steps, elapsed_ms) do
    elapsed_ms < total(steps) and
      Enum.any?(steps, &(&1.pause_at_end and &1.starts_at_ms + &1.duration_ms == elapsed_ms))
  end

  @doc "Rótulo do caminho de blocos: `Série · volta 2 de 5 › Tabata`. `nil` na raiz."
  def path_label(%{path: []}), do: nil

  def path_label(%{path: path}) do
    Enum.map_join(path, " › ", fn
      %{repeat: repeat, iteration: i, name: name} when repeat > 1 ->
        "#{name} · volta #{i} de #{repeat}"

      %{name: name} ->
        name
    end)
  end

  @doc """
  Fila para exibição: cada etapa, precedida de um cabeçalho quando muda o
  bloco (ou a volta) em que ela está.
  """
  def queue(steps) do
    steps
    |> Enum.chunk_by(&Enum.map(&1.path, fn i -> {i.id, i.iteration} end))
    |> Enum.flat_map(fn [first | _] = chunk ->
      header = if label = path_label(first), do: [%{kind: :header, label: label}], else: []
      header ++ Enum.map(chunk, &%{kind: :step, step: &1})
    end)
  end

  defp total(steps) do
    case List.last(steps) do
      nil -> 0
      last -> last.starts_at_ms + last.duration_ms
    end
  end
end
