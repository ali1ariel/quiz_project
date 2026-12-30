defmodule QuizProjectWeb.BodyMetricsDayLiveTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias QuizProject.BodyMetrics.Ingest
  alias QuizProject.Priorities.Clock

  setup :register_and_log_in_user

  # Meio-dia de Brasília é 15h UTC: as horas abaixo caem sempre no dia pedido.
  defp at(date, time), do: "#{date}T#{time}:00Z"

  defp night(date, score, deep_until) do
    stages = [
      %{"stage" => "light", "start" => at(date, "05:00"), "end" => at(date, "06:00")},
      %{"stage" => "deep", "start" => at(date, "06:00"), "end" => at(date, deep_until)}
    ]

    %{
      "type" => "sleep",
      "uid" => "sono-#{date}",
      "start" => at(date, "05:00"),
      "end" => at(date, deep_until),
      "data" => %{"sleep_score" => score, "sessions" => [%{"stages" => stages}]}
    }
  end

  defp workout(date) do
    session = %{
      "start" => at(date, "18:00"),
      "exercise_type" => "walking",
      "duration_minutes" => 30,
      "calories" => 120.4,
      "distance_meters" => 2000.0
    }

    %{
      "type" => "exercise",
      "uid" => "treino-#{date}",
      "start" => at(date, "18:00"),
      "data" => %{"sessions" => [session]}
    }
  end

  defp seed!(user) do
    today = Clock.today()
    yesterday = Date.add(today, -1)

    {:ok, _} =
      Ingest.run(user, %{
        "records" => [
          night(yesterday, 60, "08:00"),
          night(today, 90, "09:00"),
          workout(yesterday)
        ]
      })

    %{today: today, yesterday: yesterday}
  end

  test "abre em hoje, com o sono e a variação contra o dia anterior", %{conn: conn, user: user} do
    %{today: today} = seed!(user)

    {:ok, view, _html} = live(conn, ~p"/body-metrics/day")

    assert has_element?(view, ~s(#health-tab-summary[aria-current="page"]))
    assert has_element?(view, ~s(#health-week-#{today}[aria-current="date"]))
    assert has_element?(view, "[id^=health-summary-hypnogram] [data-stage=deep]")
    assert has_element?(view, ~s(#health-sleep-card [data-tone="better"]), "+30")
    assert has_element?(view, "#health-no-energy")
    assert has_element?(view, "#health-no-workouts")
    refute has_element?(view, "#health-next-day")
  end

  test "navega entre os dias pelas setas, semana e calendário", %{conn: conn, user: user} do
    %{today: today, yesterday: yesterday} = seed!(user)
    {:ok, view, _html} = live(conn, ~p"/body-metrics/day")

    view |> element("#health-previous-day") |> render_click()
    assert_patch(view, ~p"/body-metrics/day?date=#{Date.to_iso8601(yesterday)}")
    assert has_element?(view, "#health-next-day")
    refute has_element?(view, "#health-no-workouts")

    view |> element("#health-calendar-toggle") |> render_click()
    assert has_element?(view, "#health-calendar-day-#{yesterday} [data-recorded]")

    view |> element("#health-month-previous") |> render_click()
    refute has_element?(view, "#health-calendar-day-#{yesterday}")

    view |> element("#health-week-#{today}") |> render_click()
    refute has_element?(view, "#health-calendar")
    assert has_element?(view, "#health-no-workouts")
  end

  test "sem data, abre no último dia com registro", %{conn: conn, user: user} do
    earlier = Date.add(Clock.today(), -3)
    {:ok, _} = Ingest.run(user, %{"records" => [night(earlier, 70, "08:00")]})

    {:ok, view, _html} = live(conn, ~p"/body-metrics/day")
    assert has_element?(view, ~s(#health-week-#{earlier}[aria-current="date"]))

    view |> element("#body-metrics-preset-7") |> render_click()
    assert has_element?(view, ~s(#health-tab-body[href="/body-metrics?period=7"]))

    view |> element("#body-metrics-preset-1") |> render_click()
    assert_patch(view, ~p"/body-metrics/day")
    assert has_element?(view, ~s(#health-tab-body[href="/body-metrics?period=1"]))
    assert has_element?(view, "#health-sleep-card", "Pontuação")
  end

  test "data inválida ou futura cai em hoje", %{conn: conn, user: user} do
    %{today: today} = seed!(user)

    for date <- ["ontem", Date.to_iso8601(Date.add(today, 3))] do
      {:ok, view, _html} = live(conn, ~p"/body-metrics/day?date=#{date}")

      assert has_element?(view, ~s(#health-week-#{today}[aria-current="date"]))
    end
  end

  test "a legenda filtra o mapa e as seções abrem e fecham", %{conn: conn, user: user} do
    seed!(user)
    {:ok, view, _html} = live(conn, ~p"/body-metrics/day")

    view |> element("#health-stage-deep") |> render_click()
    assert has_element?(view, "[id^=health-summary-hypnogram][data-highlight=deep]")

    view |> element("#health-stage-deep") |> render_click()
    refute has_element?(view, "[data-highlight]")

    view |> element("#body-metrics-section-energy") |> render_click()
    assert has_element?(view, ~s(#body-metrics-section-energy[aria-expanded="true"]))
  end

  test "as abas mantêm o dia", %{conn: conn, user: user} do
    %{yesterday: yesterday} = seed!(user)
    date = Date.to_iso8601(yesterday)
    {:ok, view, _html} = live(conn, ~p"/body-metrics/day?date=#{date}")

    assert has_element?(view, ~s(#health-tab-sleep[href="/body-metrics/sleep?date=#{date}"]))
    assert has_element?(view, ~s(#health-tab-body[href="/body-metrics?date=#{date}"]))

    {:ok, view, _html} = live(conn, ~p"/body-metrics/sleep?date=#{date}")
    assert has_element?(view, "#health-night-facts")

    {:ok, view, _html} = live(conn, ~p"/body-metrics/activity?date=#{date}")
    assert has_element?(view, "#health-heart")
  end

  test "um período mostra as médias, mantém-se entre as abas e a barra abre o dia", %{
    conn: conn,
    user: user
  } do
    %{today: today, yesterday: yesterday} = seed!(user)
    {:ok, view, _html} = live(conn, ~p"/body-metrics/day")

    view |> element("#body-metrics-preset-7") |> render_click()
    assert_patch(view, ~p"/body-metrics/day?period=7")
    refute has_element?(view, "#health-calendar-toggle")
    # Noites de 3 h e 4 h: média de 3h 30min, sem período anterior.
    assert has_element?(view, "#health-period-sleep", "3h 30min")
    refute has_element?(view, "#health-period-sleep [data-tone]")
    assert has_element?(view, "#health-period-activity", "1 de 7")
    assert has_element?(view, ~s(#health-tab-sleep[href="/body-metrics/sleep?period=7"]))

    view |> element("#health-plot-sleep-#{yesterday}") |> render_click()
    assert_patch(view, ~p"/body-metrics/day?date=#{Date.to_iso8601(yesterday)}")
    assert has_element?(view, "#health-sleep-card")

    for tab <- ["sleep", "activity"], period <- ["30", "90", "all"] do
      {:ok, view, _html} = live(conn, "/body-metrics/#{tab}?period=#{period}")

      assert has_element?(view, ~s(#body-metrics-preset-#{period}[aria-pressed="true"]))
    end

    {:ok, view, _html} = live(conn, ~p"/body-metrics/sleep?period=90")
    assert has_element?(view, "#health-period-weekly")
    assert has_element?(view, "#health-period-stages")
    refute has_element?(view, "#health-plot-stages-#{today}")
  end

  test "o período compara com o anterior quando há dias suficientes", %{conn: conn, user: user} do
    today = Clock.today()

    nights =
      for offset <- 0..13 do
        date = Date.add(today, -offset)
        night(date, if(offset < 7, do: 80, else: 70), "09:00")
      end

    {:ok, _} = Ingest.run(user, %{"records" => nights})
    {:ok, view, _html} = live(conn, ~p"/body-metrics/sleep?period=7")

    assert has_element?(view, ~s(#health-period-nights [data-tone="better"]), "+10")
  end

  test "intervalo escolhido, intervalo sem registro e endereço inválido", %{
    conn: conn,
    user: user
  } do
    %{today: today} = seed!(user)
    {:ok, view, _html} = live(conn, ~p"/body-metrics/day")

    view |> element("#body-metrics-preset-custom") |> render_click()
    from = Date.to_iso8601(Date.add(today, -40))
    to = Date.to_iso8601(Date.add(today, -30))

    view |> element("#body-metrics-fav-dates") |> render_click()
    view |> form("#body-metrics-range", %{from: to, to: from}) |> render_submit()
    assert_patch(view, ~p"/body-metrics/day?#{[period: "custom", from: from, to: to]}")
    assert has_element?(view, "#health-empty-period")

    for query <- ["period=custom&from=ontem&to=#{to}", "period=999"] do
      {:ok, view, _html} = live(conn, "/body-metrics/day?#{query}")

      assert has_element?(view, ~s(#body-metrics-preset-1[aria-pressed="true"]))
    end
  end

  test "o período de um dia no Corpo compara com a medição anterior", %{conn: conn, user: user} do
    today = Clock.today()

    for {days, weight, fat} <- [{3, 80.0, 30.0}, {0, 79.0, 31.0}] do
      {:ok, _} =
        QuizProject.BodyMetrics.create_measurement(user, %{
          measured_at: DateTime.new!(Date.add(today, -days), ~T[15:00:00]),
          weight: weight,
          body_fat: fat,
          water: 50.0
        })
    end

    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    view |> element("#body-metrics-preset-1") |> render_click()
    assert_patch(view, ~p"/body-metrics?period=1")

    assert has_element?(view, "#body-metrics-measure-weight", "−1,0 kg")
    assert has_element?(view, "#body-metrics-day-time", "12:00")

    for {key, _, _, _} <- QuizProject.BodyMetrics.Analysis.metrics() do
      assert has_element?(view, "#body-metrics-day #body-metrics-measure-#{key}")
    end

    refute has_element?(view, "#body-metrics-panel-open")
    assert has_element?(view, "#health-calendar-toggle")
    refute has_element?(view, "#body-metrics-masses")

    view |> element("#health-previous-day") |> render_click()
    assert has_element?(view, "#body-metrics-empty-range", "neste dia")

    view |> element("#body-metrics-preset-7") |> render_click()
    assert_patch(view, ~p"/body-metrics?period=7")
    assert has_element?(view, ~s(#health-tab-sleep[href="/body-metrics/sleep?period=7"]))
    refute has_element?(view, "#health-calendar-toggle")
    assert has_element?(view, "#body-metrics-masses")
  end

  test "no Corpo, a primeira medição não tem comparação e a data futura vira hoje", %{
    conn: conn,
    user: user
  } do
    today = Clock.today()

    {:ok, _} =
      QuizProject.BodyMetrics.create_measurement(user, %{
        measured_at: DateTime.new!(today, ~T[15:00:00]),
        weight: 80.0,
        body_fat: 30.0,
        water: 50.0
      })

    future = Date.to_iso8601(Date.add(today, 5))
    {:ok, view, _html} = live(conn, ~p"/body-metrics?#{[date: future]}")

    assert has_element?(view, ~s(#body-metrics-preset-1[aria-pressed="true"]))
    refute has_element?(view, "#body-metrics-day", "desde")
    refute has_element?(view, "#body-metrics-single")

    {:ok, view, _html} = live(conn, ~p"/body-metrics?date=ontem")
    assert has_element?(view, ~s(#body-metrics-preset-30[aria-pressed="true"]))

    {:ok, view, _html} = live(conn, ~p"/body-metrics?#{[date: Date.to_iso8601(today)]}")
    refute has_element?(view, "#health-next-day")
  end

  test "o intervalo escolhido passa de uma aba para a outra", %{conn: conn} do
    query = [period: "custom", from: "2026-01-02", to: "2026-01-09"]

    {:ok, view, _html} = live(conn, ~p"/body-metrics?#{query}")
    view |> element("#health-tab-sleep") |> render_click()
    {path, _flash} = assert_redirect(view)

    assert path == ~p"/body-metrics/sleep?#{query}"
    {:ok, sleep, _html} = live(conn, path)
    assert has_element?(sleep, ~s(#body-metrics-preset-custom[aria-pressed="true"]))
    assert has_element?(sleep, ~s(#health-tab-body[href*="from=2026-01-02"]))
  end

  test "o cabeçalho das medições é o mesmo nas quatro abas", %{conn: conn, user: user} do
    {:ok, _} =
      QuizProject.BodyMetrics.create_measurement(user, %{
        measured_at: DateTime.new!(Clock.today(), ~T[15:00:00]),
        weight: 80.0,
        body_fat: 30.0
      })

    for path <- [
          "/body-metrics",
          "/body-metrics/day",
          "/body-metrics/sleep",
          "/body-metrics/activity"
        ] do
      {:ok, view, _html} = live(conn, path <> "?period=30")

      assert has_element?(view, "#health-header", "Última medição em")
      assert has_element?(view, "#health-header", "1 medição")
    end
  end

  test "sem registro nenhum, e sem ver os dados de outra conta", %{conn: conn} do
    {:ok, other} =
      QuizProject.Accounts.register_user(
        %{email: "relogio-outro@teste.com", password: "senha12345"},
        authorize?: false
      )

    seed!(other)

    {:ok, view, _html} = live(conn, ~p"/body-metrics/sleep")
    assert has_element?(view, "#health-no-sleep")

    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    assert has_element?(view, ~s(#health-tab-body[aria-current="page"]))
  end
end
