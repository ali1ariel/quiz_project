defmodule QuizProject.Plans.RunReport do
  @moduledoc """
  Relatório de uma execução de plano, refeito a partir dos eventos gravados
  (`QuizProject.Clocks.Event`) e do snapshot das etapas da sessão. Puro: não
  toca o banco, então vale para qualquer sessão e melhora sem migração.

  O tempo de uma etapa é quanto o contador *correu* dentro dela, somando as
  revisitas. Pular (seek) não conta tempo: as etapas que ficaram para trás sem
  correr viram `:skipped`. Pausas contam à parte, de um `pause` ao `play`
  seguinte (ou à parada).
  """

  @type step_status :: :complete | :partial | :skipped | :not_reached

  @doc """
  `session` precisa de `steps`, `started_at`, `ended_at` e `planned_ms`;
  `events` vêm em ordem. Devolve as etapas com `real_ms`, `started_at` (hora de
  relógio da primeira vez que correram), `status`, `diff_ms` e `pct`, mais os
  totais e a lista de pausas (`at`, `pos_ms`, `ms`).
  """
  def build(session, events) do
    state =
      Enum.reduce(events, initial(session), &apply_event/2)

    steps = Enum.map(state.steps, &finish_step(&1, state.max_pos))
    pauses = state.pauses

    %{
      steps: steps,
      active_ms: steps |> Enum.map(& &1.real_ms) |> Enum.sum(),
      planned_ms: session.planned_ms,
      pauses: pauses,
      pause_count: length(pauses),
      paused_ms: pauses |> Enum.map(& &1.ms) |> Enum.sum(),
      step_count: length(steps),
      executed_count: Enum.count(steps, &(&1.status in [:complete, :partial])),
      skipped_count: Enum.count(steps, &(&1.status == :skipped)),
      started_at: session.started_at,
      ended_at: session.ended_at,
      wall_ms: wall_ms(session)
    }
  end

  defp initial(session) do
    %{
      steps: Enum.map(session.steps || [], &new_step/1),
      running?: false,
      pos: 0,
      at: session.started_at,
      max_pos: 0,
      pause: nil,
      pauses: []
    }
  end

  # O snapshot volta do banco com chaves de texto; logo depois de criado, com átomos.
  defp new_step(raw) do
    %{
      index: field(raw, "index"),
      name: field(raw, "name"),
      path: field(raw, "path"),
      color: field(raw, "color"),
      planned_ms: field(raw, "duration_ms"),
      start_ms: field(raw, "starts_at_ms"),
      real_ms: 0,
      started_at: nil
    }
  end

  defp field(map, key), do: Map.get(map, key) || Map.get(map, String.to_existing_atom(key))

  defp apply_event(event, state) do
    state = if state.running?, do: advance(state, event.from_ms), else: state
    moved = %{state | pos: event.elapsed_ms, at: event.at}
    moved = %{moved | max_pos: max(moved.max_pos, event.elapsed_ms)}

    case event.type do
      :play ->
        %{close_pause(moved, event.at) | running?: true}

      :pause ->
        %{moved | running?: false, pause: %{at: event.at, pos_ms: event.elapsed_ms}}

      :seek ->
        moved

      type when type in [:finish, :stop] ->
        %{close_pause(moved, event.at) | running?: false}
    end
  end

  # O contador correu de `pos` até `to`: reparte esse trecho pelas etapas.
  defp advance(%{pos: from} = state, to) when to > from do
    steps =
      Enum.map(state.steps, fn step ->
        low = max(from, step.start_ms)
        high = min(to, step.start_ms + step.planned_ms)

        if high > low do
          started = step.started_at || DateTime.add(state.at, low - from, :millisecond)
          %{step | real_ms: step.real_ms + high - low, started_at: started}
        else
          step
        end
      end)

    %{state | steps: steps, max_pos: max(state.max_pos, to)}
  end

  defp advance(state, _to), do: state

  defp close_pause(%{pause: nil} = state, _at), do: state

  defp close_pause(%{pause: pause} = state, at) do
    closed = Map.put(pause, :ms, DateTime.diff(at, pause.at, :millisecond))
    %{state | pause: nil, pauses: state.pauses ++ [closed]}
  end

  defp finish_step(step, max_pos) do
    status =
      cond do
        step.planned_ms > 0 and step.real_ms >= step.planned_ms -> :complete
        step.real_ms > 0 -> :partial
        step.start_ms < max_pos -> :skipped
        true -> :not_reached
      end

    step
    |> Map.put(:status, status)
    |> Map.put(
      :diff_ms,
      if(status == :not_reached, do: nil, else: step.real_ms - step.planned_ms)
    )
    |> Map.put(:pct, pct(step))
  end

  defp pct(%{planned_ms: planned}) when planned <= 0, do: 0
  defp pct(%{real_ms: real, planned_ms: planned}), do: min(100, round(real * 100 / planned))

  defp wall_ms(%{ended_at: nil}), do: nil
  defp wall_ms(session), do: DateTime.diff(session.ended_at, session.started_at, :millisecond)
end
