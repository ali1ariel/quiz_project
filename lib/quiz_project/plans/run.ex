defmodule QuizProject.Plans.Run do
  @moduledoc """
  Execução de um plano: um contador de `QuizProject.Clocks` (countdown com a
  duração total do plano) cujo decorrido aponta a etapa corrente. Todo
  dispositivo que abre o plano enxerga o mesmo contador.

  Um plano cujo tempo total mudou depois de o contador ser criado não reaproveita
  o contador antigo: começa outro.
  """

  alias QuizProject.Clocks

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
end
