defmodule QuizProject.Clocks.Engine do
  @moduledoc """
  Cálculo puro do contador baseado em relógio.

  O tempo não é um número incrementado a cada segundo: o estado guarda
  âncoras (`accumulated_ms`, `running_since`, `duration_ms`, `status`) e
  elapsed/remaining saem de um `now` injetável. Play e pause só reescrevem
  essas âncoras — o valor congelado na pausa é o mesmo em qualquer
  dispositivo que leia o mesmo registro.
  """

  @type mode :: :countdown | :countup
  @type status :: :idle | :running | :paused | :finished

  @type clock :: %{
          optional(:id) => term(),
          optional(:owner_key) => String.t(),
          mode: mode(),
          status: status(),
          duration_ms: non_neg_integer() | nil,
          accumulated_ms: non_neg_integer(),
          running_since: DateTime.t() | nil
        }

  @type transition :: %{
          status: status(),
          accumulated_ms: non_neg_integer(),
          running_since: DateTime.t() | nil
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
    if expired?(clock, now), do: finish_transition(clock), else: {:error, :already_running}
  end

  def play(%{status: :finished}, _now), do: {:error, :finished}

  @doc "Pause: congela o decorrido em `accumulated_ms`. Countdown vencido finaliza."
  @spec pause(clock(), DateTime.t()) :: {:ok, transition()} | {:error, atom()}
  def pause(%{status: :running} = clock, now) do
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
    if expired?(clock, now) do
      finish_transition(clock)
    else
      {:ok, %{status: :finished, accumulated_ms: elapsed_ms(clock, now), running_since: nil}}
    end
  end

  def conclude(_clock, _now), do: {:error, :not_active}

  @doc "Reset: volta a `idle` com acumulado zerado, de qualquer estado."
  @spec reset(clock(), DateTime.t()) :: {:ok, transition()}
  def reset(_clock, _now) do
    {:ok, %{status: :idle, accumulated_ms: 0, running_since: nil}}
  end

  @doc "Finish preguiçoso: se o countdown venceu, devolve a transição para `finished`."
  @spec maybe_finish(clock(), DateTime.t()) :: {:finished, transition()} | :unchanged
  def maybe_finish(clock, now) do
    if expired?(clock, now), do: finish_transition_pair(clock), else: :unchanged
  end

  @doc "Mapa estável para consumidores (LiveView, PubSub, testes)."
  @spec snapshot(clock(), DateTime.t()) :: map()
  def snapshot(clock, now) do
    elapsed = elapsed_ms(clock, now)
    remaining = remaining_ms(clock, now)

    {status, elapsed, remaining, accumulated, running_since} =
      if expired?(clock, now) do
        duration = clock.duration_ms
        {:finished, duration, 0, duration, nil}
      else
        {clock.status, elapsed, remaining, clock.accumulated_ms, clock.running_since}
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
      running_since: running_since,
      accumulated_ms: accumulated,
      name: Map.get(clock, :name),
      color: Map.get(clock, :color, "blue"),
      sound: Map.get(clock, :sound),
      mute_countdown: Map.get(clock, :mute_countdown, false)
    }
  end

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
