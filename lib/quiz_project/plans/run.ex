defmodule QuizProject.Plans.Run do
  @moduledoc """
  Execução de um plano: um contador de `QuizProject.Clocks` (countdown com a
  duração total do plano) cujo decorrido aponta a etapa corrente. Todo
  dispositivo que abre o plano enxerga o mesmo contador.

  Um plano cujo tempo total mudou depois de o contador ser criado não reaproveita
  o contador antigo: começa outro.
  """

  alias QuizProject.Clocks
  alias QuizProject.Plans
  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.Progress

  def owner_key(plan), do: "plan_run:#{plan.id}"

  @doc "Snapshot da execução mais recente do plano (cria uma `idle` se preciso)."
  def current(plan, total_ms) do
    key = owner_key(plan)

    case Clocks.list_clocks(key) do
      [%{duration_ms: ^total_ms} = clock | _] -> Clocks.snapshot(clock.id)
      _ -> start_over(plan, total_ms)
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
