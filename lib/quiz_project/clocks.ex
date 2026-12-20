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
  alias QuizProject.Clocks.Notifier
  alias QuizProject.Plans.Sounds
  alias QuizProject.Repo

  resources do
    resource Clock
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

  @doc "Reset: volta a `idle` com acumulado zerado."
  def reset(id, opts \\ []) do
    transition(id, opts, &Engine.reset/2)
  end

  @doc """
  Muda o som de fim (`sound`: id do catálogo ou `"none"`) e/ou o mudo da contagem
  (`mute_countdown`). Só as chaves enviadas mudam; os outros dispositivos
  inscritos recebem o snapshot novo.
  """
  def update_sounds(id, attrs) when is_map(attrs) do
    with {:ok, changes} <- sound_changes(attrs),
         {:ok, clock} <- get_clock(id),
         {:ok, updated} <-
           clock
           |> Ash.Changeset.for_update(:set_sounds, changes, authorize?: false)
           |> Ash.update() do
      snapshot = Engine.snapshot(updated, now())
      Notifier.broadcast_updated(snapshot)
      {:ok, snapshot}
    end
  end

  defp sound_changes(attrs) do
    sound = Map.get(attrs, :sound, :keep)
    mute = Map.get(attrs, :mute_countdown, :keep)

    cond do
      sound != :keep and not (is_binary(sound) and Sounds.valid?(sound)) ->
        {:error, :invalid_sound}

      mute != :keep and not is_boolean(mute) ->
        {:error, :invalid_mute_countdown}

      true ->
        {:ok,
         for(
           {key, value} <- [sound: sound, mute_countdown: mute],
           value != :keep,
           into: %{},
           do: {key, value}
         )}
    end
  end

  defdelegate subscribe(clock_id), to: Notifier
  defdelegate topic(clock_id), to: Notifier

  defp transition(id, opts, fun) do
    now = Keyword.get(opts, :now, now())

    Repo.transaction(fn ->
      case get_clock(id) do
        {:ok, clock} ->
          case fun.(clock, now) do
            {:ok, attrs} ->
              case persist(clock, attrs) do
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
        {:ok, updated, notifications} = persist(clock, attrs)
        Ash.Notifier.notify(notifications)
        Notifier.broadcast_updated(Engine.snapshot(updated, now))
        updated

      :unchanged ->
        clock
    end
  end

  defp persist(clock, attrs) do
    clock
    |> Ash.Changeset.for_update(:sync_state, attrs, authorize?: false)
    |> Ash.update(return_notifications?: true)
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
