defmodule QuizProject.Plans.Run do
  @moduledoc """
  Execução de um plano: um contador de `QuizProject.Clocks` (countdown com a
  duração total do plano) cujo decorrido aponta a etapa corrente. Todo
  dispositivo que abre o plano enxerga o mesmo contador.

  Um plano cujo tempo total mudou depois de o contador ser criado não reaproveita
  o contador antigo: começa outro.

  Play e pular passam por `play/1` e `seek/2` daqui, e não direto pelo contador,
  porque é aqui que se sabe onde a execução deve parar sozinha: o fim de um
  cronômetro com `pause_at_end` (ver `QuizProject.Plans.Progress.next_pause/2`).
  """

  alias QuizProject.Clocks
  alias QuizProject.Plans
  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.Progress
  alias QuizProject.Plans.Sounds
  alias QuizProject.Priorities
  alias QuizProject.Priorities.ActivityPlans

  def owner_key(plan), do: "plan_run:#{plan.id}"

  @doc """
  Play de uma execução de plano: retoma (ou inicia) e arma a próxima parada
  automática a partir de onde a execução ficou.
  """
  def play(clock_id, opts \\ []),
    do: Clocks.play(clock_id, Keyword.put(opts, :auto_pause_at, next_pause_fun(clock_id)))

  @doc "Pula para `target_ms` rearmando a próxima parada automática."
  def seek(clock_id, target_ms, opts \\ []),
    do:
      Clocks.seek(
        clock_id,
        target_ms,
        Keyword.put(opts, :auto_pause_at, next_pause_fun(clock_id))
      )

  @doc "Liga ou desliga a parada ao fim de uma etapa só nesta execução."
  def set_pause(clock_id, step_index, pause?, opts \\ []) do
    case plan_steps(clock_id) do
      {steps, _clock} ->
        next_pause = fn overrides, elapsed ->
          steps |> Progress.apply_pause_overrides(overrides) |> Progress.next_pause(elapsed)
        end

        Clocks.put_pause_override(clock_id, step_index, pause?, next_pause, opts)

      nil ->
        {:error, :not_found}
    end
  end

  # Função que, dado o decorrido em que a transição deixa a execução, devolve o
  # fim do próximo cronômetro que pede pausa. Um contador que não é de plano (ou
  # cujo plano sumiu) fica sem parada automática.
  defp next_pause_fun(clock_id) do
    case steps(clock_id) do
      nil -> nil
      steps -> &Progress.next_pause(steps, &1)
    end
  end

  defp steps(clock_id) do
    case plan_steps(clock_id) do
      {steps, clock} -> Progress.apply_pause_overrides(steps, clock.pause_overrides)
      nil -> nil
    end
  end

  defp plan_steps(clock_id) do
    with {:ok, %{owner_key: "plan_run:" <> plan_id} = clock} <- Clocks.get_clock(clock_id),
         {:ok, plan} <- Plans.get_plan(plan_id) do
      {Flatten.run(plan.tree).steps, clock}
    else
      _ -> nil
    end
  end

  @doc "Snapshot da execução mais recente do plano (cria uma `idle` se preciso)."
  def current(plan, total_ms) do
    key = owner_key(plan)

    case Clocks.list_clocks(key) do
      [%{duration_ms: ^total_ms} = clock | _] -> Clocks.snapshot(clock.id)
      _ -> start_over(plan, total_ms)
    end
  end

  @doc """
  A execução de plano do usuário que está rodando ou pausada (a que roda tem
  prioridade sobre a pausada; entre iguais, a mexida por último), ou `nil`.
  Base do atalho e do resumo na barra de navegação: traz a etapa atual, as
  próximas, os alertas de som e as atividades ligadas ao plano.
  """
  def active(%{id: user_id} = user) do
    plans = Map.new(Plans.list_plans("user:#{user_id}"), &{owner_key(&1), &1})

    plans
    |> Map.keys()
    |> Clocks.list_active()
    |> Enum.sort_by(&(&1.status != :running))
    |> List.first()
    |> case do
      nil -> nil
      snapshot -> summary(Map.fetch!(plans, snapshot.owner_key), snapshot, user)
    end
  end

  @finished_window_hours 24

  @doc """
  A execução de plano que terminou há pouco (até 24 h), para o atalho mostrar
  "Plano concluído" até a tela final ser aberta; `nil` se não houver.
  """
  def finished(%{id: user_id}) do
    plans = Map.new(Plans.list_plans("user:#{user_id}"), &{owner_key(&1), &1})
    since = DateTime.add(DateTime.utc_now(), -@finished_window_hours * 3600, :second)

    with [_ | _] = keys <- Map.keys(plans),
         %{} = clock <- Clocks.latest_finished(keys, since) do
      plan = Map.fetch!(plans, clock.owner_key)
      %{status: :finished, clock_id: clock.id, plan_id: plan.id, name: plan.name}
    else
      _ -> nil
    end
  end

  defp summary(plan, snapshot, user) do
    %{steps: steps, total_ms: total} = Flatten.run(plan.tree)
    steps = Progress.apply_pause_overrides(steps, snapshot.pause_overrides)
    loc = Progress.locate(steps, snapshot.elapsed_ms)
    current = if loc, do: loc.step, else: List.last(steps)
    upcoming = if current, do: Enum.drop(steps, current.index + 1), else: []

    %{
      clock_id: snapshot.id,
      plan_id: plan.id,
      name: plan.name,
      status: snapshot.status,
      auto_paused?:
        snapshot.status == :paused and Progress.at_auto_pause?(steps, snapshot.elapsed_ms),
      remaining_ms: snapshot.remaining_ms,
      elapsed_ms: min(snapshot.elapsed_ms, total),
      total_ms: total,
      step: current && step_info(current, plan),
      step_count: length(steps),
      upcoming: upcoming |> Enum.take(2) |> Enum.map(&%{name: &1.name, color: &1.color}),
      more: max(length(upcoming) - 2, 0),
      segments:
        Enum.map(steps, &%{index: &1.index, color: &1.color, duration_ms: &1.duration_ms}),
      alerts: Enum.map(steps, &alert(&1, plan)),
      countdown_sound: Sounds.countdown(),
      activities: activities(plan.id, user)
    }
  end

  defp step_info(step, _plan) do
    %{
      index: step.index,
      name: step.name,
      color: step.color,
      start_ms: step.starts_at_ms,
      end_ms: step.starts_at_ms + step.duration_ms
    }
  end

  # `[fim da etapa, som do fim, bip dos 3 últimos segundos?]`, na ordem das etapas.
  defp alert(step, plan) do
    [
      step.starts_at_ms + step.duration_ms,
      Sounds.for_step(step, plan.sounds),
      not step.mute_countdown
    ]
  end

  @doc """
  Atividades do usuário ligadas ao plano (as descartadas ficam de fora), cada
  uma com o checklist, para o resumo da execução.
  """
  def activities(plan_id, user) do
    plan_id
    |> ActivityPlans.list_activities(user)
    |> Enum.filter(&(&1.status in [:pendente, :concluida]))
    |> Enum.map(fn activity ->
      %{
        id: activity.id,
        title: activity.title,
        done?: activity.status == :concluida,
        tasks:
          activity.id
          |> Priorities.list_activity_tasks()
          |> Enum.map(&%{id: &1.id, title: &1.title, done?: &1.done})
      }
    end)
  end

  @doc "Conclui ou reabre uma atividade do plano, a pedido do resumo. Só as ligadas ao plano."
  def toggle_activity(plan_id, activity_id, user) do
    with {:ok, activity} <- linked_activity(plan_id, activity_id, user) do
      if activity.status == :concluida,
        do: Priorities.reopen_activity(activity, user),
        else: Priorities.complete_activity(activity, user)
    end
  end

  @doc "Marca ou desmarca um item do checklist de uma atividade ligada ao plano."
  def toggle_task(plan_id, activity_id, task_id, user) do
    with {:ok, activity} <- linked_activity(plan_id, activity_id, user),
         %{} = task <- Enum.find(Priorities.list_activity_tasks(activity.id), &(&1.id == task_id)) do
      Priorities.toggle_activity_task(task, activity, user)
    else
      nil -> {:error, :not_found}
      error -> error
    end
  end

  defp linked_activity(plan_id, activity_id, user) do
    case Enum.find(ActivityPlans.list_activities(plan_id, user), &(&1.id == activity_id)) do
      nil -> {:error, :not_found}
      activity -> {:ok, activity}
    end
  end

  @doc "Nova execução, parada no início."
  def start_over(plan, total_ms) do
    with {:ok, clock} <-
           Clocks.create_clock(owner_key(plan), %{mode: :countdown, duration_ms: total_ms}) do
      Clocks.snapshot(clock.id)
    end
  end

  @doc """
  O que o histórico (`QuizProject.Clocks.History`) guarda de uma execução de
  plano ao iniciar: o plano, o nome e as etapas como estão agora. Vazio para
  qualquer contador que não seja de uma execução de plano.
  """
  def session_meta(%{owner_key: "plan_run:" <> plan_id}) do
    case Plans.get_plan(plan_id) do
      {:ok, plan} ->
        %{plan_id: plan.id, name: plan.name, steps: snapshot(Flatten.run(plan.tree).steps)}

      {:error, _} ->
        %{}
    end
  end

  def session_meta(_clock), do: %{}

  defp snapshot(steps) do
    Enum.map(steps, fn step ->
      %{
        index: step.index,
        name: step.name,
        path: Progress.path_label(step),
        color: step.color,
        duration_ms: step.duration_ms,
        starts_at_ms: step.starts_at_ms
      }
    end)
  end
end
