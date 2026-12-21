defmodule QuizProjectWeb.PlansLive.ExecutionParts do
  @moduledoc """
  Peças do histórico de execução de um plano: chip de resultado, barra do
  plano (o que foi executado, por cor de etapa) e formatação de horários.
  Horários em Brasília, UTC-3 fixo (ver `QuizProject.Priorities.Clock`).
  """
  use QuizProjectWeb, :html

  alias QuizProject.Plans.Duration
  alias QuizProject.Plans.Executions
  alias QuizProject.Plans.Palette

  @weekdays ~w(seg ter qua qui sex sáb dom)
  @hatch "repeating-linear-gradient(135deg, #a1a1aa 0 2px, #f4f4f5 2px 5px)"

  def hatch, do: @hatch

  def clock(ms), do: Duration.short(ms)

  defp local(at), do: DateTime.add(at, -3, :hour)

  @doc "Hora com segundos: `18:02:10`."
  def hms(%DateTime{} = at), do: at |> local() |> Calendar.strftime("%H:%M:%S")

  defp short_date(date_or_datetime) do
    Calendar.strftime(date_or_datetime, "%a %d/%m",
      abbreviated_day_of_week_names: &Enum.at(@weekdays, &1 - 1)
    )
  end

  @doc "Título de um dia da lista: `Hoje · dom 20/12` ou `sáb 19/12`."
  def day_label(date, today) do
    if date == today, do: "Hoje · #{short_date(date)}", else: short_date(date)
  end

  @doc "Início da execução por extenso: `dom 20/12, 18:02:10`."
  def started_label(%{started_at: at}), do: "#{short_date(local(at))}, #{hms(at)}"

  @doc "Diferença contra o previsto: `−0:15`, `+0:05` ou `—`."
  def diff_label(nil), do: "—"
  def diff_label(0), do: "—"
  def diff_label(ms) when ms < 0, do: "−" <> clock(-ms)
  def diff_label(ms), do: "+" <> clock(ms)

  @doc "Início de uma etapa no relógio, ou `—` se nunca correu."
  def step_start(%{started_at: nil}), do: "—"
  def step_start(%{started_at: at}), do: hms(at)

  def status_label(%{status: :complete}), do: "Completa"
  def status_label(%{status: :partial, pct: pct}), do: "Parcial · #{pct}%"
  def status_label(%{status: :skipped}), do: "Pulada"
  def status_label(%{status: :not_reached}), do: "Não alcançada"

  @doc "Etapa que não correu inteira como previsto (para destacar)."
  def off?(%{status: status}), do: status in [:partial, :skipped, :not_reached]

  @doc "O que a execução fez, para a linha da lista: `11:30 de 12:00`."
  def main_label(%{session: %{outcome: :in_progress}}), do: "Sem fim registrado"

  def main_label(%{session: %{outcome: outcome} = session})
      when outcome in [:stopped, :concluded],
      do: "Em #{clock(session.elapsed_ms)} de #{clock(session.planned_ms)}"

  def main_label(%{session: session, report: report}),
    do: "#{clock(report.active_ms)} de #{clock(session.planned_ms)}"

  def extra_label(%{session: %{outcome: :in_progress} = session}),
    do: "iniciada às #{hms(session.started_at)}"

  def extra_label(%{report: report}), do: Executions.extra(report)

  attr :outcome, :atom, required: true

  def chip(assigns) do
    ~H"""
    <span class={[
      "inline-flex h-6 items-center whitespace-nowrap rounded-full px-2.5 text-xs font-bold",
      chip_class(@outcome)
    ]}>
      {chip_label(@outcome)}
    </span>
    """
  end

  defp chip_class(:completed), do: "bg-success/15 text-success"
  defp chip_class(:concluded), do: "bg-info/15 text-info"
  defp chip_class(:stopped), do: "bg-base-300"
  defp chip_class(:in_progress), do: "bg-warning/25"

  defp chip_label(:completed), do: "Concluído"
  defp chip_label(:concluded), do: "Concluído antes do fim"
  defp chip_label(:stopped), do: "Parado"
  defp chip_label(:in_progress), do: "Ainda não concluído"

  attr :steps, :any, default: nil, doc: "etapas do relatório; `nil` = sem registro do que correu"
  attr :class, :string, default: "h-3"

  @doc "Uma faixa por etapa: executado na cor da etapa, o resto hachurado."
  def plan_bar(%{steps: nil} = assigns) do
    ~H"""
    <div class={["w-full rounded-[2px] bg-base-300", @class]} aria-hidden="true"></div>
    """
  end

  def plan_bar(assigns) do
    ~H"""
    <div class={["flex gap-px", @class]} aria-hidden="true">
      <div
        :for={step <- @steps}
        class="flex overflow-hidden rounded-[2px]"
        style={"flex: #{step.planned_ms} 1 0"}
      >
        <div style={"flex: #{ran(step)} 1 0; background: #{Palette.hex(step.color)}"}></div>
        <div style={"flex: #{step.planned_ms - ran(step)} 1 0; background: #{hatch()}"}></div>
      </div>
    </div>
    """
  end

  defp ran(%{real_ms: real, planned_ms: planned}), do: min(real, planned)
end
