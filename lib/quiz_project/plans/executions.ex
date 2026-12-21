defmodule QuizProject.Plans.Executions do
  @moduledoc """
  Histórico de execuções de um plano: junta as sessões e os eventos de
  `QuizProject.Clocks.History` com o relatório de `QuizProject.Plans.RunReport`.

  Uma execução `:in_progress` ("ainda não concluído") não tem relatório: o
  decorrido dela não é gravado, só o que aconteceu até agora.
  """

  alias QuizProject.Clocks.History
  alias QuizProject.Plans.RunReport

  @page_size 20

  @doc """
  Uma página de dias com suas execuções, a partir de `before` (o `cursor`
  devolvido pela página anterior, ou `nil`). Devolve `{dias, mais?, cursor}`.
  Cada dia é `%{id: "2026-12-20", date: ~D[...], entries: [...]}`.
  """
  def list_page(plan_id, before) do
    sessions = History.plan_sessions_page(plan_id, before, @page_size)
    events = History.events_by_session(Enum.map(sessions, & &1.id))

    days =
      sessions
      |> Enum.map(&entry(&1, Map.get(events, &1.id, [])))
      |> Enum.chunk_by(&History.local_date(&1.session.started_at))
      |> Enum.map(fn [first | _] = entries ->
        date = History.local_date(first.session.started_at)
        %{id: Date.to_iso8601(date), date: date, entries: entries}
      end)

    case List.last(sessions) do
      nil -> {[], false, nil}
      last -> {days, History.plan_sessions_before?(plan_id, last.started_at), last.started_at}
    end
  end

  @doc "Quantas execuções o plano tem."
  defdelegate count(plan_id), to: History, as: :count_plan_sessions

  @doc """
  Uma execução fechada do plano com o relatório, ou `{:error, :not_found}`
  (outra pessoa, outro plano ou ainda não concluída).
  """
  def get(plan_id, session_id) do
    with {:ok, session} <- History.get_session(session_id),
         true <- session.plan_id == plan_id and session.outcome != :in_progress do
      events = session.id |> List.wrap() |> History.events_by_session() |> Map.get(session.id, [])
      {:ok, entry(session, events)}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc "A execução mais recente do contador (para a tela de concluído), ou `nil`."
  def latest_for_clock(clock_id) do
    case History.last_session(clock_id) do
      %{plan_id: plan_id} = session when not is_nil(plan_id) ->
        events = History.events_by_session([session.id])
        entry(session, Map.get(events, session.id, []))

      _ ->
        nil
    end
  end

  @doc "Linha de resumo: `11:30 ativos · 2 pausas · 1 etapa pulada`."
  def summary(%{active_ms: active} = report) do
    Enum.join(
      ["#{QuizProject.Plans.Duration.short(active)} ativos"] ++ extras(report),
      " · "
    )
  end

  @doc "O que sobra do resumo sem o tempo: `2 pausas · 1 etapa pulada` ou `sem pausas`."
  def extra(report) do
    case extras(report) do
      [] -> "sem pausas"
      parts -> Enum.join(parts, " · ")
    end
  end

  defp extras(report) do
    pauses =
      case report.pause_count do
        0 -> []
        1 -> ["1 pausa"]
        n -> ["#{n} pausas"]
      end

    skipped =
      case report.skipped_count do
        0 -> []
        1 -> ["1 etapa pulada"]
        n -> ["#{n} etapas puladas"]
      end

    pauses ++ skipped
  end

  defp entry(%{outcome: :in_progress} = session, _events), do: %{session: session, report: nil}
  defp entry(session, events), do: %{session: session, report: RunReport.build(session, events)}
end
