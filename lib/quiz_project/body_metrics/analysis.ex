defmodule QuizProject.BodyMetrics.Analysis do
  @moduledoc """
  Catálogo das métricas da aba Saúde e as contas sobre um conjunto de medições:
  resumo do intervalo, tendência por período e comparação entre períodos. A
  tela e o MCP usam a mesma regra de melhora e piora.
  """
  alias QuizProject.BodyMetrics.Series

  # {campo, nome, unidade, casas decimais}
  @metrics [
    {:weight, "Peso", "kg", 1},
    {:body_fat, "Gordura corporal", "%", 1},
    {:fat_mass, "Massa gorda", "kg", 2},
    {:muscle_mass, "Massa muscular", "kg", 2},
    {:bone, "Massa óssea", "kg", 1},
    {:water, "Água corporal", "%", 1},
    {:protein, "Proteína", "%", 1},
    {:visceral_fat, "Gordura visceral", "", 0},
    {:subcutaneous_fat, "Gordura subcutânea", "%", 1},
    {:bmi, "IMC", "", 1},
    {:bmr, "TMB", "kcal", 0},
    {:metabolic_age, "Idade metabólica", "anos", 0}
  ]

  # Para que lado a medida melhora; as demais melhoram caindo.
  @higher_is_better [:muscle_mass, :bone, :water, :protein, :bmr]

  # Intervalo sem medições que já conta como pausa.
  @gap_days 14

  def metrics, do: @metrics
  def keys, do: Enum.map(@metrics, &elem(&1, 0))
  def better_when(key), do: if(key in @higher_is_better, do: :higher, else: :lower)

  # Datas sempre em Brasília (UTC-3 fixo).
  def local_date(m), do: m.measured_at |> DateTime.add(-3, :hour) |> DateTime.to_date()

  @doc "Se a medida melhorou ou piorou; `nil` sem diferença ou sem comparação."
  def tone(_key, value, start, _decimals) when is_nil(value) or is_nil(start), do: nil

  def tone(key, value, start, decimals) do
    # Arredonda como a variação exibida, para "±0,0" não contar como mudança.
    diff = Float.round((value - start) / 1, decimals)

    cond do
      diff == 0 -> nil
      diff > 0 == (better_when(key) == :higher) -> :better
      true -> :worse
    end
  end

  @doc "Resumo de cada métrica nas medições dadas (em ordem de data)."
  def summary(measurements, keys \\ keys()) do
    %{
      count: length(measurements),
      first_date: measurements |> List.first() |> date(),
      last_date: measurements |> List.last() |> date(),
      pauses: pauses(measurements),
      metrics: Map.new(keys, &{&1, metric_summary(measurements, &1)})
    }
  end

  defp metric_summary(measurements, key) do
    {_, name, unit, decimals} = List.keyfind(@metrics, key, 0)
    points = for m <- measurements, v = Series.value(m, key), v != nil, do: {local_date(m), v}
    base = %{name: name, unit: unit, better_when: better_when(key), count: length(points)}

    case points do
      [] ->
        base

      [{first_date, first} | _] ->
        {last_date, last} = List.last(points)
        {min_date, min} = Enum.min_by(points, &elem(&1, 1))
        {max_date, max} = Enum.max_by(points, &elem(&1, 1))
        days = Date.diff(last_date, first_date)

        Map.merge(base, %{
          first: round2(first),
          last: round2(last),
          change: round2(last - first),
          change_per_week: if(days >= 7, do: round2((last - first) / days * 7)),
          trend: tone(key, last, first, decimals) || :unchanged,
          min: %{value: round2(min), date: min_date},
          max: %{value: round2(max), date: max_date},
          average: round2(average(Enum.map(points, &elem(&1, 1))))
        })
    end
  end

  @doc """
  Série das métricas, uma linha por medição, dia, semana ou mês. Nos grupos,
  cada valor é a média das medições do período. Com `average_7d?` (só por
  medição), é a média dos 7 dias anteriores, usando também as de `all`.
  """
  def trend(measurements, all, keys, group_by, average_7d? \\ false)

  def trend(measurements, all, keys, :measurement, average_7d?) do
    smoothed =
      Map.new(keys, fn key ->
        points = Series.points(measurements, all, &Series.value(&1, key), average_7d?)
        {key, Map.new(points, fn {m, v} -> {m.id, round2(v)} end)}
      end)

    Enum.map(measurements, fn m ->
      %{period: local_date(m), count: 1, values: Map.new(keys, &{&1, smoothed[&1][m.id]})}
    end)
  end

  def trend(measurements, _all, keys, group_by, _average_7d?) do
    measurements
    |> Enum.group_by(&bucket(local_date(&1), group_by))
    |> Enum.sort_by(&elem(&1, 0), Date)
    |> Enum.map(fn {period, group} ->
      %{period: period, count: length(group), values: averages(group, keys)}
    end)
  end

  @doc "Médias de dois períodos e a diferença do primeiro para o segundo."
  def compare(before, later, keys \\ keys()) do
    a = averages(before, keys)
    b = averages(later, keys)

    Map.new(keys, fn key ->
      {_, name, unit, decimals} = List.keyfind(@metrics, key, 0)
      change = if a[key] && b[key], do: round2(b[key] - a[key])

      {key,
       %{
         name: name,
         unit: unit,
         better_when: better_when(key),
         before: a[key],
         after: b[key],
         change: change,
         trend: change && (tone(key, b[key], a[key], decimals) || :unchanged)
       }}
    end)
  end

  defp averages(measurements, keys) do
    Map.new(keys, fn key ->
      values = for m <- measurements, v = Series.value(m, key), v != nil, do: v
      {key, if(values != [], do: round2(average(values)))}
    end)
  end

  # Trechos sem pesagem, para não ler uma lacuna como estabilidade.
  defp pauses(measurements) do
    measurements
    |> Enum.map(&local_date/1)
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.filter(fn [a, b] -> Date.diff(b, a) >= @gap_days end)
    |> Enum.map(fn [a, b] -> %{from: a, to: b, days: Date.diff(b, a)} end)
  end

  defp bucket(date, :day), do: date
  defp bucket(date, :week), do: Date.beginning_of_week(date)
  defp bucket(date, :month), do: Date.beginning_of_month(date)

  defp date(nil), do: nil
  defp date(m), do: local_date(m)

  defp average(values), do: Enum.sum(values) / length(values)
  defp round2(value), do: Float.round(value / 1, 2)
end
