defmodule QuizProject.BodyMetrics.DayStats do
  @moduledoc """
  Médias e totais dos dias do relógio num conjunto de datas, sobre o índice de
  `QuizProject.BodyMetrics.Day`. Serve ao período inteiro e a cada barra dele.
  """

  @day_minutes 1440
  # Os horários são contados a partir das 18h, para 23h50 e 00h10 ficarem perto.
  @evening 18 * 60
  @stages [:awake, :rem, :light, :deep]

  @doc "Médias de cada métrica nos `dates` que têm registro dela; `nil` sem nenhum."
  def averages(index, dates) do
    recorded = Enum.filter(dates, &recorded?(index, &1))
    nights = for date <- dates, night = index.sleep[date], do: night.main
    staged = Enum.filter(nights, & &1.totals)
    energy = for date <- dates, score = index.energy[date], do: score
    temperature = for date <- dates, value = index.temperature[date], do: value

    %{
      nights: length(nights),
      asleep: mean(Enum.map(nights, & &1.asleep)),
      score: mean(for night <- nights, night.score, do: night.score),
      awakenings: mean(for night <- staged, do: night.awakenings),
      stages:
        if(staged != [],
          do:
            Map.new(@stages, fn stage -> {stage, mean(Enum.map(staged, & &1.totals[stage]))} end)
        ),
      bed: mean(Enum.map(nights, &since_evening(&1.from))),
      wake: mean(Enum.map(nights, &since_evening(&1.to))),
      energy_days: length(energy),
      energy: mean(energy),
      temperature_days: length(temperature),
      temperature: mean(temperature),
      # Um dia com registro e sem treino conta como zero; sem registro, não conta.
      minutes: mean(Enum.map(recorded, &minutes(index, &1)))
    }
  end

  @doc "Treinos dos `dates`, em ordem."
  def workouts(index, dates), do: Enum.flat_map(dates, &Map.get(index.workouts, &1, []))

  @doc "Se o dia tem sono, Energy Score ou treino."
  def recorded?(index, date),
    do: Enum.any?([index.sleep, index.energy, index.workouts], &Map.has_key?(&1, date))

  @doc "Minuto do relógio (0 a 1439) de um valor contado a partir das 18h."
  def clock_minute(since_evening), do: rem(round(since_evening) + @evening, @day_minutes)

  defp since_evening(at),
    do: rem(at.hour * 60 + at.minute - @evening + @day_minutes, @day_minutes)

  defp minutes(index, date),
    do: index.workouts |> Map.get(date, []) |> Enum.map(& &1.minutes) |> Enum.sum()

  defp mean([]), do: nil
  defp mean(values), do: Enum.sum(values) / length(values)
end
