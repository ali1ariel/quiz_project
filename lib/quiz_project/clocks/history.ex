defmodule QuizProject.Clocks.History do
  @moduledoc """
  Histórico de execuções dos contadores (`QuizProject.Clocks.Session`) e, nas
  execuções de plano, o registro de eventos (`QuizProject.Clocks.Event`).

  `record/3` é chamado por `QuizProject.Clocks` a cada transição persistida,
  na mesma transação, e traduz a mudança de estado em abrir ou fechar uma
  sessão e em gravar o evento. Isso inclui o fim preguiçoso: o `ended_at` de
  um countdown que venceu com o app fechado é o instante do vencimento, não o
  da leitura.
  """
  require Ash.Query

  alias QuizProject.Clocks.Engine
  alias QuizProject.Clocks.Event
  alias QuizProject.Clocks.Session
  alias QuizProject.Plans.Run
  alias QuizProject.Repo

  @list_limit 100
  # Brasília é UTC-3 fixo (ver `QuizProject.Priorities.Clock`).
  @offset_hours -3

  @doc """
  Sessões do dono, as mais recentes primeiro (até #{@list_limit}).
  """
  def list_sessions(owner_key) when is_binary(owner_key) do
    Session
    |> Ash.Query.filter(owner_key == ^owner_key)
    |> Ash.Query.sort(started_at: :desc)
    |> Ash.Query.limit(@list_limit)
    |> Ash.read!(authorize?: false)
  end

  @doc "Uma sessão pelo id."
  def get_session(id), do: Ash.get(Session, id, authorize?: false)

  @doc "A sessão mais recente do contador, ou `nil`."
  def last_session(clock_id) do
    Session
    |> Ash.Query.filter(clock_id == ^clock_id)
    |> Ash.Query.sort(started_at: :desc)
    |> Ash.Query.limit(1)
    |> Ash.read!(authorize?: false)
    |> List.first()
  end

  @doc "Quantas execuções o plano tem."
  def count_plan_sessions(plan_id) do
    Session
    |> Ash.Query.filter(plan_id == ^plan_id)
    |> Ash.count!(authorize?: false)
  end

  @doc """
  Uma página de execuções do plano, as mais recentes primeiro, começando
  antes de `before` (`nil` = do começo). A página termina sempre no fim de um
  dia (Brasília): o dia da última execução vem inteiro, para um dia nunca ficar
  partido entre duas páginas.
  """
  def plan_sessions_page(plan_id, before, limit) do
    base = Ash.Query.filter(Session, plan_id == ^plan_id)
    query = if before, do: Ash.Query.filter(base, started_at < ^before), else: base

    page =
      query
      |> Ash.Query.sort(started_at: :desc)
      |> Ash.Query.limit(limit)
      |> Ash.read!(authorize?: false)

    case List.last(page) do
      nil ->
        []

      last ->
        day_start = last.started_at |> local_date() |> day_start_utc()
        cutoff = last.started_at

        rest =
          base
          |> Ash.Query.filter(started_at >= ^day_start and started_at < ^cutoff)
          |> Ash.Query.sort(started_at: :desc)
          |> Ash.read!(authorize?: false)

        page ++ rest
    end
  end

  @doc "Há execuções do plano anteriores a `before`?"
  def plan_sessions_before?(plan_id, before) do
    Session
    |> Ash.Query.filter(plan_id == ^plan_id and started_at < ^before)
    |> Ash.Query.limit(1)
    |> Ash.read!(authorize?: false)
    |> Kernel.!=([])
  end

  @doc "Eventos das sessões, em ordem, agrupados por `session_id`."
  def events_by_session(session_ids) when is_list(session_ids) do
    Event
    |> Ash.Query.filter(session_id in ^session_ids)
    |> Ash.Query.sort(at: :asc, id: :asc)
    |> Ash.read!(authorize?: false)
    |> Enum.group_by(& &1.session_id)
  end

  @doc "Dia (Brasília) de um instante."
  def local_date(%DateTime{} = at),
    do: at |> DateTime.add(@offset_hours, :hour) |> DateTime.to_date()

  defp day_start_utc(date),
    do: DateTime.new!(date, ~T[00:00:00.000000], "Etc/UTC") |> DateTime.add(-@offset_hours, :hour)

  @doc """
  Registra a transição `clock` (antes) -> `attrs` (depois). Só interessam as
  que mexem no andamento: abrir (`idle` -> `running`), retomar, pausar, pular
  (seek), terminar e zerar. Precisa rodar dentro de uma transação.
  """
  @spec record(map(), map(), DateTime.t()) :: :ok
  def record(clock, attrs, now) do
    case change(clock, attrs, now) do
      :ignore ->
        :ok

      :open ->
        open(clock, now)

      {:event, event} ->
        lock(clock)
        if session = open_session(clock), do: add_event(session, event)
        :ok

      {:close, session_attrs, event} ->
        close(clock, session_attrs, event)
    end
  end

  defp change(%{status: :idle}, %{status: :running}, _now), do: :open

  defp change(%{status: :paused}, %{status: :running, accumulated_ms: acc}, now),
    do: {:event, event(:play, now, acc, acc)}

  defp change(%{status: :running} = clock, %{status: :running, accumulated_ms: acc}, now),
    do: {:event, event(:seek, now, Engine.elapsed_ms(clock, now), acc)}

  defp change(%{status: :paused} = clock, %{status: :paused, accumulated_ms: acc}, now),
    do: {:event, event(:seek, now, clock.accumulated_ms, acc)}

  defp change(%{status: :running} = clock, %{status: :paused, accumulated_ms: acc}, now),
    do: {:event, event(:pause, pause_instant(clock, acc, now), acc, acc)}

  defp change(%{status: from} = clock, %{status: :finished} = attrs, now)
       when from in [:running, :paused] do
    ended_at = expiry(clock, now)

    from_ms =
      if from == :running, do: Engine.elapsed_ms(clock, ended_at), else: clock.accumulated_ms

    {:close,
     %{
       outcome: finish_outcome(clock, attrs),
       ended_at: ended_at,
       elapsed_ms: attrs.accumulated_ms
     }, event(:finish, ended_at, from_ms, attrs.accumulated_ms)}
  end

  defp change(%{status: from} = clock, %{status: :idle}, now) when from in [:running, :paused] do
    elapsed = Engine.elapsed_ms(clock, now)

    {:close, %{outcome: :stopped, ended_at: now, elapsed_ms: elapsed},
     event(:stop, now, elapsed, elapsed)}
  end

  defp change(_clock, _attrs, _now), do: :ignore

  # Countdown que vence (ou chega ao fim por seek) fecha com o acumulado igual
  # à duração; `Engine.conclude/2` fecha antes, com o decorrido real. É essa
  # diferença que separa `:completed` de `:concluded`.
  defp finish_outcome(%{duration_ms: duration}, %{accumulated_ms: elapsed})
       when is_integer(duration) and elapsed < duration,
       do: :concluded

  defp finish_outcome(_clock, _attrs), do: :completed

  defp event(type, at, from_ms, elapsed_ms),
    do: %{type: type, at: at, from_ms: from_ms, elapsed_ms: elapsed_ms}

  defp open(clock, now) do
    lock(clock)

    if open_session(clock) == nil do
      base = %{
        clock_id: clock.id,
        owner_key: clock.owner_key,
        name: clock.name,
        color: clock.color,
        mode: clock.mode,
        planned_ms: clock.duration_ms,
        started_at: now
      }

      session =
        Session
        |> Ash.Changeset.for_create(:open, Map.merge(base, Run.session_meta(clock)),
          authorize?: false
        )
        |> Ash.create!(return_notifications?: true)
        |> elem(0)

      add_event(session, event(:play, now, 0, 0))
    end

    :ok
  end

  # `Session` e `Event` não têm notifiers: as notificações devolvidas dentro da
  # transação (`return_notifications?`) não têm destinatário e são descartadas
  # de propósito.

  # Sem sessão aberta (contador que já rodava antes do histórico existir) não há o que fechar.
  defp close(clock, attrs, event) do
    lock(clock)

    case open_session(clock) do
      nil ->
        :ok

      session ->
        session
        |> Ash.Changeset.for_update(:close, attrs, authorize?: false)
        |> Ash.update!(return_notifications?: true)

        add_event(session, event)
    end
  end

  # Só execuções de plano guardam eventos: o cronômetro simples não precisa deles.
  defp add_event(%{plan_id: nil}, _event), do: :ok

  defp add_event(session, event) do
    Event
    |> Ash.Changeset.for_create(:record, Map.put(event, :session_id, session.id),
      authorize?: false
    )
    |> Ash.create!(return_notifications?: true)

    :ok
  end

  # Pausa à mão acontece agora; a automática (`auto_pause_at_ms`) aconteceu
  # quando o decorrido alcançou a marca, que pode ter sido antes de alguém ler
  # o contador — as duas chegam aqui como a mesma transição.
  defp pause_instant(%{running_since: since, accumulated_ms: before}, acc, now)
       when not is_nil(since) do
    at = DateTime.add(since, acc - before, :millisecond)
    if DateTime.compare(at, now) == :gt, do: now, else: at
  end

  defp pause_instant(_clock, _acc, now), do: now

  # Countdown rodando termina no instante em que o tempo acabou; qualquer outro
  # caminho até `finished` (seek, play num contador vencido) termina agora.
  defp expiry(%{status: :running, running_since: since} = clock, now) when not is_nil(since) do
    expired_at = DateTime.add(since, clock.duration_ms - clock.accumulated_ms, :millisecond)
    if DateTime.compare(expired_at, now) == :gt, do: now, else: expired_at
  end

  defp expiry(_clock, now), do: now

  # Dois aparelhos podem transicionar o mesmo contador ao mesmo tempo: o lock
  # serializa o "tem sessão aberta?" para não abrir nem fechar duas vezes.
  defp lock(clock) do
    Repo.query!("SELECT pg_advisory_xact_lock(hashtext($1))", ["clock_session:#{clock.id}"])
  end

  defp open_session(clock) do
    clock_id = clock.id

    Session
    |> Ash.Query.filter(clock_id == ^clock_id and outcome == :in_progress)
    |> Ash.Query.limit(1)
    |> Ash.read!(authorize?: false)
    |> List.first()
  end
end
