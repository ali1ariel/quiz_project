defmodule QuizProject.Clocks.Engine do
  @moduledoc """
  Cálculo puro do contador baseado em relógio.

  O tempo não é um número incrementado a cada segundo: o estado guarda
  âncoras (`accumulated_ms`, `running_since`, `duration_ms`, `status`) e
  elapsed/remaining saem de um `now` injetável. Play e pause só reescrevem
  essas âncoras — o valor congelado na pausa é o mesmo em qualquer
  dispositivo que leia o mesmo registro.

  `auto_pause_at_ms` é uma âncora a mais: um decorrido em que o contador para
  sozinho e fica esperando play. Como tudo aqui, ela não depende de ninguém
  estar olhando — quem ler o registro depois calcula a mesma pausa no mesmo
  ponto (ver `pending/2`). Nos planos de cronômetros é o fim de um cronômetro
  marcado com `pause_at_end` (ver `QuizProject.Plans.Run`).
  """

  @type mode :: :countdown | :countup
  @type status :: :idle | :running | :paused | :finished

  @type clock :: %{
          optional(:id) => term(),
          optional(:owner_key) => String.t(),
          optional(:auto_pause_at_ms) => non_neg_integer() | nil,
          mode: mode(),
          status: status(),
          duration_ms: non_neg_integer() | nil,
          accumulated_ms: non_neg_integer(),
          running_since: DateTime.t() | nil
        }

  @type transition :: %{
          :status => status(),
          :accumulated_ms => non_neg_integer(),
          :running_since => DateTime.t() | nil,
          optional(:auto_pause_at_ms) => non_neg_integer() | nil
        }

  @doc "Milissegundos já corridos em `now`."
  @spec elapsed_ms(clock(), DateTime.t()) :: non_neg_integer()
  def elapsed_ms(%{status: :running, accumulated_ms: acc, running_since: since}, now)
      when not is_nil(since) do
    acc + max(0, DateTime.diff(now, since, :millisecond))
  end

  def elapsed_ms(%{accumulated_ms: acc}, _now), do: acc

  @doc """
  Milissegundos restantes. `nil` em countup sem duração.
  """
  @spec remaining_ms(clock(), DateTime.t()) :: non_neg_integer() | nil
  def remaining_ms(%{duration_ms: nil}, _now), do: nil

  def remaining_ms(%{duration_ms: duration} = clock, now) do
    max(0, duration - elapsed_ms(clock, now))
  end

  @doc "Contador em execução, com duração (prazo do countdown ou limite do count-up), que já a alcançou."
  @spec expired?(clock(), DateTime.t()) :: boolean()
  def expired?(%{status: :running, duration_ms: duration} = clock, now)
      when is_integer(duration) do
    elapsed_ms(clock, now) >= duration
  end

  def expired?(_clock, _now), do: false

  @doc """
  Decorrido da pausa automática já vencida, ou `nil`. Um contador rodando que
  alcançou `auto_pause_at_ms` deveria estar pausado exatamente ali — e não onde
  o relógio chegou enquanto ninguém olhava.
  """
  @spec due_auto_pause(clock(), DateTime.t()) :: non_neg_integer() | nil
  def due_auto_pause(%{status: :running} = clock, now) do
    at = Map.get(clock, :auto_pause_at_ms)

    if is_integer(at) and elapsed_ms(clock, now) >= at and before_end?(clock, at), do: at
  end

  def due_auto_pause(_clock, _now), do: nil

  # Pausa marcada no fim (ou além) do countdown não pausa nada: o contador termina.
  defp before_end?(%{duration_ms: duration}, at) when is_integer(duration), do: at < duration
  defp before_end?(_clock, _at), do: true

  @doc """
  Play: `idle` começa do zero; `paused` retoma sem perder o acumulado.
  Countdown já vencido vira `finished` em vez de retomar.
  """
  @spec play(clock(), DateTime.t()) :: {:ok, transition()} | {:error, atom()}
  def play(%{status: :idle}, now) do
    {:ok, %{status: :running, accumulated_ms: 0, running_since: now}}
  end

  def play(%{status: :paused} = clock, now) do
    if expired_if_resumed?(clock, now) do
      finish_transition(clock)
    else
      {:ok, %{status: :running, accumulated_ms: clock.accumulated_ms, running_since: now}}
    end
  end

  def play(%{status: :running} = clock, now) do
    case due_auto_pause(clock, now) do
      nil ->
        if expired?(clock, now), do: finish_transition(clock), else: {:error, :already_running}

      # Pausa automática vencida e ainda não gravada: o play retoma dali.
      at ->
        {:ok, %{status: :running, accumulated_ms: at, running_since: now, auto_pause_at_ms: nil}}
    end
  end

  def play(%{status: :finished}, _now), do: {:error, :finished}

  @doc "Pause: congela o decorrido em `accumulated_ms`. Countdown vencido finaliza."
  @spec pause(clock(), DateTime.t()) :: {:ok, transition()} | {:error, atom()}
  def pause(%{status: :running} = clock, now) do
    case due_auto_pause(clock, now) do
      nil ->
        if expired?(clock, now) do
          finish_transition(clock)
        else
          {:ok,
           %{
             status: :paused,
             accumulated_ms: elapsed_ms(clock, now),
             running_since: nil
           }}
        end

      at ->
        {:ok, auto_pause_attrs(at)}
    end
  end

  def pause(_clock, _now), do: {:error, :not_running}

  @doc """
  Seek: move o decorrido de um contador ativo (`running` ou `paused`) sem
  mudar o estado. Alcançar a duração de um countdown o finaliza.
  """
  @spec seek(clock(), integer(), DateTime.t()) :: {:ok, transition()} | {:error, atom()}
  def seek(%{status: status} = clock, elapsed_ms, now)
      when status in [:running, :paused] and is_integer(elapsed_ms) do
    target = max(0, elapsed_ms)

    cond do
      is_integer(clock.duration_ms) and target >= clock.duration_ms ->
        finish_transition(clock)

      status == :running ->
        {:ok, %{status: :running, accumulated_ms: target, running_since: now}}

      true ->
        {:ok, %{status: :paused, accumulated_ms: target, running_since: nil}}
    end
  end

  def seek(_clock, _elapsed_ms, _now), do: {:error, :not_active}

  @doc """
  Conclui um contador ativo (`running` ou `paused`) mesmo antes do fim: vira
  `finished` guardando o decorrido real em `accumulated_ms`. É o que distingue
  uma conclusão antecipada de um countdown que venceu (esse sempre fecha com
  `accumulated_ms == duration_ms`). Countdown já vencido conclui normalmente.
  """
  @spec conclude(clock(), DateTime.t()) :: {:ok, transition()} | {:error, atom()}
  def conclude(%{status: status} = clock, now) when status in [:running, :paused] do
    case due_auto_pause(clock, now) do
      nil ->
        if expired?(clock, now) do
          finish_transition(clock)
        else
          {:ok, %{status: :finished, accumulated_ms: elapsed_ms(clock, now), running_since: nil}}
        end

      # Parou sozinho antes: concluir fecha no ponto da parada, não onde o relógio chegou.
      at ->
        {:ok, %{status: :finished, accumulated_ms: at, running_since: nil}}
    end
  end

  def conclude(_clock, _now), do: {:error, :not_active}

  @doc """
  Reset: volta a `idle` com acumulado zerado, de qualquer estado. Desarma
  também a pausa automática — quem recomeçar arma a sua.
  """
  @spec reset(clock(), DateTime.t()) :: {:ok, transition()}
  def reset(_clock, _now) do
    {:ok,
     %{
       status: :idle,
       accumulated_ms: 0,
       running_since: nil,
       auto_pause_at_ms: nil,
       pause_overrides: %{}
     }}
  end

  @doc """
  Transição que o tempo já causou e que ninguém gravou ainda: a pausa
  automática vencida ou o fim do countdown. É o que torna preguiçoso o fim de
  um contador (e a parada dele) com o app fechado.
  """
  @spec pending(clock(), DateTime.t()) ::
          {:auto_paused, transition()} | {:finished, transition()} | :unchanged
  def pending(clock, now) do
    case due_auto_pause(clock, now) do
      nil -> if expired?(clock, now), do: finish_transition_pair(clock), else: :unchanged
      at -> {:auto_paused, auto_pause_attrs(at)}
    end
  end

  @doc "Mapa estável para consumidores (LiveView, PubSub, testes)."
  @spec snapshot(clock(), DateTime.t()) :: map()
  def snapshot(clock, now) do
    elapsed = elapsed_ms(clock, now)
    remaining = remaining_ms(clock, now)

    {status, elapsed, remaining, accumulated, running_since} =
      case due_auto_pause(clock, now) do
        nil ->
          if expired?(clock, now) do
            duration = clock.duration_ms
            {:finished, duration, 0, duration, nil}
          else
            {clock.status, elapsed, remaining, clock.accumulated_ms, clock.running_since}
          end

        at ->
          {:paused, at, remaining_at(clock, at), at, nil}
      end

    %{
      id: Map.get(clock, :id),
      owner_key: Map.get(clock, :owner_key),
      mode: clock.mode,
      status: status,
      duration_ms: clock.duration_ms,
      elapsed_ms: elapsed,
      remaining_ms: remaining,
      server_now: now,
      pause_overrides: Map.get(clock, :pause_overrides) || %{},
      running_since: running_since,
      accumulated_ms: accumulated,
      name: Map.get(clock, :name),
      color: Map.get(clock, :color, "blue"),
      sound: Map.get(clock, :sound),
      mute_countdown: Map.get(clock, :mute_countdown, false)
    }
  end

  # A parada automática zera a própria marca: quem ler depois não pausa de novo
  # no mesmo ponto, e o play seguinte arma a próxima (ver `QuizProject.Plans.Run`).
  defp auto_pause_attrs(at),
    do: %{status: :paused, accumulated_ms: at, running_since: nil, auto_pause_at_ms: nil}

  defp remaining_at(%{duration_ms: nil}, _at), do: nil
  defp remaining_at(%{duration_ms: duration}, at), do: max(0, duration - at)

  defp expired_if_resumed?(%{mode: :countdown, duration_ms: duration} = clock, _now)
       when is_integer(duration) do
    clock.accumulated_ms >= duration
  end

  defp expired_if_resumed?(_clock, _now), do: false

  defp finish_transition(clock) do
    {:ok, finish_attrs(clock)}
  end

  defp finish_transition_pair(clock), do: {:finished, finish_attrs(clock)}

  defp finish_attrs(%{duration_ms: duration}) when is_integer(duration) do
    %{status: :finished, accumulated_ms: duration, running_since: nil}
  end
end
