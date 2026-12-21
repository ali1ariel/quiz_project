defmodule QuizProject.Clocks do
  @moduledoc """
  Contadores sincronizados baseados em relógio.

  Cada registro é uma primitiva genérica (`owner_key` + `id`). Play e pause
  reescrevem âncoras de tempo; qualquer dispositivo que leia o mesmo `id`
  calcula o mesmo elapsed/remaining. Mudanças de estado são publicadas em
  `clock:{id}` via `QuizProject.Clocks.Notifier`.

  Autorização de dono fica com o consumidor — este domínio só persiste e
  transiciona.
  """
  use Ash.Domain
  require Ash.Query

  alias QuizProject.Clocks.Clock
  alias QuizProject.Clocks.Engine
  alias QuizProject.Clocks.History
  alias QuizProject.Clocks.Notifier
  alias QuizProject.Clocks.Session
  alias QuizProject.Plans.Sounds
  alias QuizProject.Repo

  resources do
    resource Clock
    resource Session
    resource QuizProject.Clocks.Event
  end

  @doc "Cria um contador em `idle` para a chave opaca `owner_key`."
  def create_clock(owner_key, attrs) when is_binary(owner_key) and is_map(attrs) do
    attrs = normalize_create_attrs(attrs)

    with :ok <- validate_create(attrs) do
      Clock
      |> Ash.Changeset.for_create(
        :create,
        %{owner_key: owner_key, mode: attrs.mode, duration_ms: attrs.duration_ms},
        authorize?: false
      )
      |> Ash.create()
    end
  end

  @doc "Um contador pelo id."
  def get_clock(id) do
    Ash.get(Clock, id, authorize?: false)
  end

  @doc "Contadores da chave, mais recentes primeiro. Aplica finish preguiçoso."
  def list_clocks(owner_key) when is_binary(owner_key) do
    Clock
    |> Ash.Query.filter(owner_key == ^owner_key)
    |> Ash.Query.sort(inserted_at: :desc)
    |> Ash.read!(authorize?: false)
    |> Enum.map(&lazy_finish!(&1, now()))
  end

  @doc """
  O contador mais recente das chaves que terminou desde `since`, ou `nil`.
  """
  def latest_finished(owner_keys, %DateTime{} = since) when is_list(owner_keys) do
    Clock
    |> Ash.Query.filter(owner_key in ^owner_keys and status == :finished and updated_at >= ^since)
    |> Ash.Query.sort(updated_at: :desc)
    |> Ash.Query.limit(1)
    |> Ash.read!(authorize?: false)
    |> List.first()
  end

  @doc """
  Snapshots dos contadores das chaves que estão rodando ou pausados, o mais
  recente primeiro. Aplica o finish preguiçoso: um countdown vencido sai daqui.
  """
  def list_active(owner_keys) when is_list(owner_keys) do
    now = now()

    Clock
    |> Ash.Query.filter(owner_key in ^owner_keys and status in [:running, :paused])
    |> Ash.Query.sort(updated_at: :desc)
    |> Ash.read!(authorize?: false)
    |> Enum.map(&Engine.snapshot(lazy_finish!(&1, now), now))
    |> Enum.filter(&(&1.status in [:running, :paused]))
  end

  @doc """
  Snapshot atual. Countdown vencido é persistido como `finished` e publicado.
  """
  def snapshot(id, opts \\ []) do
    now = Keyword.get(opts, :now, now())

    with {:ok, clock} <- get_clock(id) do
      clock = lazy_finish!(clock, now)
      {:ok, Engine.snapshot(clock, now)}
    end
  end

  @doc "Play: inicia em `idle` ou retoma em `paused`."
  def play(id, opts \\ []) do
    transition(id, opts, &Engine.play/2)
  end

  @doc "Pause: congela o decorrido. Só vale em `running`."
  def pause(id, opts \\ []) do
    transition(id, opts, &Engine.pause/2)
  end

  @doc "Seek: leva o decorrido a `elapsed_ms` mantendo rodando ou pausado."
  def seek(id, elapsed_ms, opts \\ []) do
    transition(id, opts, &Engine.seek(&1, elapsed_ms, &2))
  end

  @doc """
  Conclui o contador agora, mesmo antes do fim: fecha a sessão como
  `:concluded` com o decorrido real. Só vale em `running` ou `paused`.
  """
  def conclude(id, opts \\ []) do
    transition(id, opts, &Engine.conclude/2)
  end

  @doc "Reset: volta a `idle` com acumulado zerado."
  def reset(id, opts \\ []) do
    transition(id, opts, &Engine.reset/2)
  end

  @doc """
  O cronômetro simples do dono: o mais recente da chave ou, se ainda não há,
  um novo parado (countdown de 5 minutos). A criação é serializada por chave
  para dois aparelhos abrindo ao mesmo tempo não criarem dois.
  """
  def current(owner_key) when is_binary(owner_key) do
    Repo.transaction(fn ->
      Repo.query!("SELECT pg_advisory_xact_lock(hashtext($1))", [owner_key])

      clock =
        case latest(owner_key) do
          nil ->
            {:ok, clock} = create_clock(owner_key, %{mode: :countdown, duration_ms: 300_000})
            clock

          clock ->
            clock
        end

      Engine.snapshot(lazy_finish!(clock, now()), now())
    end)
  end

  defp latest(owner_key) do
    Clock
    |> Ash.Query.filter(owner_key == ^owner_key)
    |> Ash.Query.sort(inserted_at: :desc)
    |> Ash.Query.limit(1)
    |> Ash.read!(authorize?: false)
    |> List.first()
  end

  @doc """
  Configura o cronômetro (`mode`, `duration_ms`, `name`, `color`, `sound`,
  `mute_countdown`; só as chaves enviadas mudam). Só vale parado: devolve
  `{:error, :not_idle}` com o contador rodando, pausado ou finalizado. Os outros
  dispositivos inscritos recebem o snapshot novo.
  """
  def configure(id, attrs) when is_map(attrs) do
    with {:ok, clock} <- get_clock(id),
         :ok <- ensure_idle(clock),
         {:ok, changes} <- configure_changes(clock, attrs),
         {:ok, updated} <-
           clock
           |> Ash.Changeset.for_update(:configure, changes, authorize?: false)
           |> Ash.update() do
      snapshot = Engine.snapshot(updated, now())
      Notifier.broadcast_updated(snapshot)
      {:ok, snapshot}
    end
  end

  defp ensure_idle(%{status: :idle}), do: :ok
  defp ensure_idle(_clock), do: {:error, :not_idle}

  @configurable [:mode, :duration_ms, :name, :color, :sound, :mute_countdown]

  defp configure_changes(clock, attrs) do
    changes = Map.take(attrs, @configurable)

    merged = %{
      mode: Map.get(changes, :mode, clock.mode),
      duration_ms: Map.get(changes, :duration_ms, clock.duration_ms)
    }

    with :ok <- validate_create(merged),
         {:ok, changes} <- put_name(changes),
         :ok <- validate_color(changes),
         :ok <- validate_sound(changes) do
      validate_mute(changes)
    end
  end

  defp put_name(%{name: name} = changes) when is_binary(name) do
    trimmed = String.trim(name)

    if String.length(trimmed) <= 80,
      do: {:ok, %{changes | name: if(trimmed == "", do: nil, else: trimmed)}},
      else: {:error, :invalid_name}
  end

  defp put_name(%{name: nil} = changes), do: {:ok, changes}
  defp put_name(%{name: _} = _changes), do: {:error, :invalid_name}
  defp put_name(changes), do: {:ok, changes}

  defp validate_color(%{color: color}) do
    if QuizProject.Plans.Palette.valid?(color), do: :ok, else: {:error, :invalid_color}
  end

  defp validate_color(_changes), do: :ok

  defp validate_sound(%{sound: sound}) do
    if is_binary(sound) and Sounds.valid?(sound), do: :ok, else: {:error, :invalid_sound}
  end

  defp validate_sound(_changes), do: :ok

  defp validate_mute(%{mute_countdown: mute} = changes) do
    if is_boolean(mute), do: {:ok, changes}, else: {:error, :invalid_mute_countdown}
  end

  defp validate_mute(changes), do: {:ok, changes}

  @doc "Histórico de execuções do dono (`QuizProject.Clocks.Session`), mais recentes primeiro."
  defdelegate list_sessions(owner_key), to: History

  defdelegate subscribe(clock_id), to: Notifier
  defdelegate topic(clock_id), to: Notifier

  defp transition(id, opts, fun) do
    now = Keyword.get(opts, :now, now())

    Repo.transaction(fn ->
      case get_clock(id) do
        {:ok, clock} ->
          case fun.(clock, now) do
            {:ok, attrs} ->
              case persist(clock, attrs, now) do
                {:ok, updated, notifications} -> {updated, notifications}
                {:error, error} -> Repo.rollback(error)
              end

            {:error, reason} ->
              Repo.rollback(reason)
          end

        {:error, error} ->
          Repo.rollback(error)
      end
    end)
    |> case do
      {:ok, {clock, notifications}} ->
        Ash.Notifier.notify(notifications)
        snapshot = Engine.snapshot(clock, now)
        Notifier.broadcast_updated(snapshot)
        {:ok, snapshot}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp lazy_finish!(clock, now) do
    case Engine.maybe_finish(clock, now) do
      {:finished, attrs} ->
        {:ok, {updated, notifications}} =
          Repo.transaction(fn ->
            {:ok, updated, notifications} = persist(clock, attrs, now)
            {updated, notifications}
          end)

        Ash.Notifier.notify(notifications)
        Notifier.broadcast_updated(Engine.snapshot(updated, now))
        updated

      :unchanged ->
        clock
    end
  end

  # Sempre dentro de uma transação: o histórico é gravado junto com o estado.
  defp persist(clock, attrs, now) do
    with {:ok, updated, notifications} <-
           clock
           |> Ash.Changeset.for_update(:sync_state, attrs, authorize?: false)
           |> Ash.update(return_notifications?: true) do
      :ok = History.record(clock, attrs, now)
      {:ok, updated, notifications}
    end
  end

  defp validate_create(%{mode: mode, duration_ms: duration}) do
    cond do
      mode == :countdown and not (is_integer(duration) and duration >= 1) ->
        {:error, :duration_required}

      is_integer(duration) and duration < 1 ->
        {:error, :invalid_duration}

      mode in [:countdown, :countup] ->
        :ok

      true ->
        {:error, :invalid_mode}
    end
  end

  defp normalize_create_attrs(attrs) do
    %{
      mode: normalize_mode(Map.get(attrs, :mode) || Map.get(attrs, "mode")),
      duration_ms:
        normalize_duration(Map.get(attrs, :duration_ms) || Map.get(attrs, "duration_ms"))
    }
  end

  defp normalize_mode(mode) when mode in [:countdown, :countup], do: mode
  defp normalize_mode("countdown"), do: :countdown
  defp normalize_mode("countup"), do: :countup
  defp normalize_mode(other), do: other

  defp normalize_duration(nil), do: nil
  defp normalize_duration(""), do: nil
  defp normalize_duration(value) when is_integer(value), do: value

  defp normalize_duration(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} -> int
      _ -> value
    end
  end

  defp normalize_duration(other), do: other

  defp now, do: DateTime.utc_now()
end
