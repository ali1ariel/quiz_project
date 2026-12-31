defmodule QuizProject.BodyMetrics.Day do
  @moduledoc """
  Os dados do relógio organizados por dia de Brasília. O sono conta no dia em que
  se acordou; o registro mais longo do dia é a noite e os demais são cochilos.
  """

  @stages %{"awake" => :awake, "rem" => :rem, "light" => :light, "deep" => :deep}
  @asleep [:rem, :light, :deep]

  @doc "Indexa por dia os registros de sono, Energy Score, temperatura e exercício."
  def index(records) do
    by_type = Enum.group_by(records, & &1.type)
    sleep = sleep_by_date(Map.get(by_type, "sleep", []))

    %{
      sleep: sleep,
      energy: energy_by_date(Map.get(by_type, "energy_score", [])),
      temperature: temperature_by_date(sleep, Map.get(by_type, "skin_temperature", [])),
      workouts: workouts_by_date(Map.get(by_type, "exercise", []))
    }
  end

  @doc "Dias com sono, Energy Score ou treino."
  def recorded_days(index) do
    [index.sleep, index.energy, index.workouts]
    |> Enum.flat_map(&Map.keys/1)
    |> MapSet.new()
  end

  @doc "O dia anterior a `date` mais próximo que está em `map`, ou `nil`."
  def previous_date(map, date) do
    map
    |> Map.keys()
    |> Enum.filter(&Date.before?(&1, date))
    |> Enum.max(Date, fn -> nil end)
  end

  @doc "Média dos batimentos por minuto dentro da noite, ou `nil` sem leituras."
  def sleep_heart_rate(nil, _records), do: nil

  def sleep_heart_rate(night, records) do
    values =
      for record <- records,
          point <- record.data["series"] || [],
          at = local(point["start"]),
          at != nil,
          NaiveDateTime.compare(at, night.from) != :lt,
          NaiveDateTime.compare(at, night.to) != :gt,
          is_number(point["bpm"]),
          do: point["bpm"]

    if values != [], do: round(Enum.sum(values) / length(values))
  end

  @doc "Faixa de frequência cardíaca de cada hora do dia: `%{hora => %{min, avg, max}}`."
  def hourly_heart_rate(records, date) do
    records
    |> Enum.filter(fn record ->
      is_number(record.data["bpm"]) and
        NaiveDateTime.to_date(local(record.start_at)) == date
    end)
    |> Enum.group_by(&local(&1.start_at).hour)
    |> Map.new(fn {hour, records} -> {hour, range(records)} end)
  end

  @doc "Faixa de frequência cardíaca de cada dia: `%{data => %{min, avg, max}}`."
  def daily_heart_rate(records) do
    records
    |> Enum.filter(&is_number(&1.data["bpm"]))
    |> Enum.group_by(&NaiveDateTime.to_date(local(&1.start_at)))
    |> Map.new(fn {date, records} -> {date, range(records)} end)
  end

  # Uma medição avulsa vem sem mínimo e máximo, e pesa como uma leitura só.
  defp range(records) do
    weights = Enum.map(records, &reading_count/1)

    total =
      records
      |> Enum.zip(weights)
      |> Enum.reduce(0, fn {record, weight}, sum -> sum + record.data["bpm"] * weight end)

    %{
      min: records |> Enum.map(&(&1.data["min"] || &1.data["bpm"])) |> Enum.min() |> round(),
      avg: round(total / Enum.sum(weights)),
      max: records |> Enum.map(&(&1.data["max"] || &1.data["bpm"])) |> Enum.max() |> round()
    }
  end

  # Quanto o registro pesa numa média: o relógio agrupa as leituras em pacotes de
  # tamanho variável (de 2 a 60 numa amostra de 2026), e o app manda a lista
  # inteira em `series` — `series_count` só existe no resumo que o MCP devolve.
  # Sem isto, um fragmento de 4 minutos pesaria igual a uma hora cheia.
  defp reading_count(record), do: max(length(record.data["series"] || []), 1)

  defp sleep_by_date(records) do
    records
    |> Enum.filter(& &1.end_at)
    |> Enum.map(&night/1)
    |> Enum.group_by(&NaiveDateTime.to_date(&1.to))
    |> Map.new(fn {date, nights} ->
      main = Enum.max_by(nights, & &1.in_bed)
      naps = nights |> List.delete(main) |> Enum.sort_by(& &1.from, NaiveDateTime)
      {date, %{main: main, naps: naps}}
    end)
  end

  defp night(record) do
    from = local(record.start_at)
    to = local(record.end_at)

    segments =
      for session <- record.data["sessions"] || [],
          stage <- session["stages"] || [],
          name = @stages[stage["stage"]],
          start = local(stage["start"]),
          finish = local(stage["end"]),
          start != nil and finish != nil do
        %{stage: name, from: minutes(start, from), to: minutes(finish, from)}
      end

    segments = Enum.sort_by(segments, & &1.from)
    totals = totals(segments)
    in_bed = record.data["duration_minutes"] || minutes(to, from)

    %{
      from: from,
      to: to,
      segments: segments,
      totals: totals,
      span: max(minutes(to, from), 1),
      in_bed: in_bed,
      # Sem estágios, o relógio só informa o intervalo na cama.
      asleep: if(totals, do: Enum.sum(Enum.map(@asleep, &totals[&1])), else: in_bed),
      awakenings: totals && awakenings(segments),
      score: record.data["sleep_score"]
    }
  end

  defp totals([]), do: nil

  defp totals(segments) do
    Enum.reduce(segments, %{awake: 0, rem: 0, light: 0, deep: 0}, fn segment, totals ->
      Map.update!(totals, segment.stage, &(&1 + segment.to - segment.from))
    end)
  end

  # O trecho acordado que encerra a noite é o despertar final, não um despertar.
  defp awakenings(segments) do
    segments |> Enum.drop(-1) |> Enum.count(&(&1.stage == :awake))
  end

  defp energy_by_date(records) do
    for record <- records,
        score = record.data["score"],
        is_number(score),
        into: %{} do
      # O Energy Score vem carimbado à meia-noite UTC do dia que descreve.
      {DateTime.to_date(record.start_at), round(score)}
    end
  end

  defp temperature_by_date(sleep, records) do
    for {date, %{main: main}} <- sleep,
        matching = Enum.filter(records, &during?(&1, main)),
        matching != [],
        into: %{} do
      weights = Enum.map(matching, &reading_count/1)

      total =
        matching
        |> Enum.zip(weights)
        |> Enum.reduce(0, fn {record, weight}, sum -> sum + record.data["celsius"] * weight end)

      {date, Float.round(total / Enum.sum(weights), 1)}
    end
  end

  defp during?(record, night) do
    at = local(record.start_at)

    is_number(record.data["celsius"]) and NaiveDateTime.compare(at, night.from) != :lt and
      NaiveDateTime.compare(at, night.to) == :lt
  end

  defp workouts_by_date(records) do
    records
    |> Enum.flat_map(fn record -> record.data["sessions"] || [] end)
    |> Enum.map(&workout/1)
    |> Enum.reject(&is_nil(&1.from))
    |> Enum.sort_by(& &1.from, NaiveDateTime)
    |> Enum.group_by(&NaiveDateTime.to_date(&1.from))
  end

  defp workout(session) do
    %{
      from: local(session["start"]),
      type: session["exercise_type"],
      title: session["custom_title"],
      minutes: session["duration_minutes"] || 0,
      calories: session["calories"] && round(session["calories"]),
      distance_km: session["distance_meters"] && session["distance_meters"] / 1000,
      mean_heart_rate: session["mean_heart_rate"] && round(session["mean_heart_rate"]),
      max_heart_rate: session["max_heart_rate"] && round(session["max_heart_rate"])
    }
  end

  defp minutes(later, earlier), do: NaiveDateTime.diff(later, earlier, :second) / 60

  # Brasília é UTC-3 fixo (ver `QuizProject.Priorities.Clock`).
  defp local(%DateTime{} = at), do: at |> DateTime.add(-3, :hour) |> DateTime.to_naive()

  defp local(text) when is_binary(text) do
    case DateTime.from_iso8601(text) do
      {:ok, at, _offset} -> local(at)
      _ -> nil
    end
  end

  defp local(_value), do: nil
end
