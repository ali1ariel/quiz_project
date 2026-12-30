defmodule QuizProject.BodyMetrics.DayTest do
  use ExUnit.Case, async: true

  alias QuizProject.BodyMetrics.Day

  defp record(type, start, finish, data) do
    %{type: type, start_at: instant(start), end_at: finish && instant(finish), data: data}
  end

  defp instant(text) do
    {:ok, at, _} = DateTime.from_iso8601(text)
    at
  end

  defp stage(name, from, to), do: %{"stage" => name, "start" => from, "end" => to}

  defp sleep(start, finish, stages, score \\ 80) do
    data = %{"sleep_score" => score, "sessions" => [%{"stages" => stages}]}
    record("sleep", start, finish, data)
  end

  test "a noite conta no dia em que se acordou, em Brasília" do
    # Das 23h de 17/12 às 7h de 18/12.
    index = Day.index([sleep("2026-12-18T02:00:00Z", "2026-12-18T10:00:00Z", [])])

    assert Map.keys(index.sleep) == [~D[2026-12-18]]
  end

  test "o registro mais longo é a noite e os outros são cochilos" do
    index =
      Day.index([
        sleep("2026-12-27T19:47:00Z", "2026-12-27T20:58:00Z", []),
        sleep("2026-12-27T05:43:00Z", "2026-12-27T12:11:00Z", [])
      ])

    assert %{main: main, naps: [nap]} = index.sleep[~D[2026-12-27]]
    assert main.in_bed == 388
    assert nap.in_bed == 71
  end

  test "o tempo dormido não conta o acordado, nem o despertar final conta como despertar" do
    index =
      Day.index([
        sleep("2026-12-20T03:00:00Z", "2026-12-20T04:00:00Z", [
          stage("light", "2026-12-20T03:00:00Z", "2026-12-20T03:20:00Z"),
          stage("awake", "2026-12-20T03:20:00Z", "2026-12-20T03:25:00Z"),
          stage("deep", "2026-12-20T03:25:00Z", "2026-12-20T03:50:00Z"),
          stage("awake", "2026-12-20T03:50:00Z", "2026-12-20T04:00:00Z")
        ])
      ])

    night = index.sleep[~D[2026-12-20]].main

    assert night.asleep == 45.0
    assert night.totals.awake == 15.0
    assert night.awakenings == 1
  end

  test "sem estágios vale o tempo na cama, sem inventar totais" do
    data = %{"duration_minutes" => 24, "sleep_score" => nil, "sessions" => [%{}]}

    index =
      Day.index([record("sleep", "2026-12-12T07:33:00Z", "2026-12-12T07:57:00Z", data)])

    night = index.sleep[~D[2026-12-12]].main

    assert night.asleep == 24
    assert night.totals == nil
    assert night.awakenings == nil
  end

  test "ignora estágio desconhecido e instante ilegível" do
    index =
      Day.index([
        sleep("2026-12-20T03:00:00Z", "2026-12-20T04:00:00Z", [
          stage("sonho", "2026-12-20T03:00:00Z", "2026-12-20T03:20:00Z"),
          stage("rem", "ontem", "2026-12-20T03:25:00Z")
        ])
      ])

    assert index.sleep[~D[2026-12-20]].main.segments == []
  end

  test "treino conta no dia local em que começou" do
    session = %{"start" => "2026-12-03T01:01:00Z", "duration_minutes" => 75}

    index =
      Day.index([record("exercise", "2026-12-03T01:01:00Z", nil, %{"sessions" => [session]})])

    assert [%{minutes: 75, calories: nil}] = index.workouts[~D[2026-12-02]]
  end

  test "frequência por hora junta a medição avulsa, sem mínimo e máximo" do
    records = [
      record("heart_rate", "2026-12-29T13:00:00Z", nil, %{
        "bpm" => 80,
        "min" => 70,
        "max" => 90,
        "series_count" => 3
      }),
      record("heart_rate", "2026-12-29T13:30:00Z", nil, %{"bpm" => 60, "series_count" => 0})
    ]

    assert Day.hourly_heart_rate(records, ~D[2026-12-29]) == %{
             10 => %{min: 60, avg: 75, max: 90}
           }

    assert Day.hourly_heart_rate(records, ~D[2026-12-28]) == %{}
  end

  test "frequência no sono usa só as leituras dentro da noite" do
    index = Day.index([sleep("2026-12-20T03:00:00Z", "2026-12-20T04:00:00Z", [])])
    night = index.sleep[~D[2026-12-20]].main

    series = [
      %{"start" => "2026-12-20T02:59:00Z", "bpm" => 120},
      %{"start" => "2026-12-20T03:10:00Z", "bpm" => 60},
      %{"start" => "2026-12-20T03:20:00Z", "bpm" => 62}
    ]

    records = [record("heart_rate", "2026-12-20T03:00:00Z", nil, %{"series" => series})]

    assert Day.sleep_heart_rate(night, records) == 61
    assert Day.sleep_heart_rate(night, []) == nil
    assert Day.sleep_heart_rate(nil, records) == nil
  end
end
