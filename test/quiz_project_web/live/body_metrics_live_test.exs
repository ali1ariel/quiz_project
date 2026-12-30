defmodule QuizProjectWeb.BodyMetricsLiveTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias QuizProject.BodyMetrics

  setup :register_and_log_in_user

  @csv """
  DATE,TIME,SOURCE,WEIGHT,BODY_FAT,WATER,PROTEIN,BONE,MUSCLE
  2026-01-02,08:00:00,x,70,28,52,14,3.2,66
  2026-01-03,08:00:00,x,69.5,,,,,
  2026-03-03,08:00:00,x,69,27,53,14,3.2,67
  """

  defp upload(conn, content) do
    {:ok, view, _html} = live(conn, ~p"/settings?tab=health")
    view |> element("#body-metrics-import-open") |> render_click()

    view
    |> file_input("#body-metrics-import-form", :csv, [
      %{name: "m.csv", content: content, type: "text/csv"}
    ])
    |> render_upload("m.csv")

    view
  end

  defp register! do
    {:ok, user} =
      QuizProject.Accounts.register_user(
        %{email: "saude#{System.unique_integer([:positive])}@teste.com", password: "senha12345"},
        authorize?: false
      )

    user
  end

  defp import!(user, csv) do
    {:ok, preview} = BodyMetrics.preview_import(user, csv)
    {:ok, _} = BodyMetrics.import_measurements(user, preview)
    BodyMetrics.list_measurements(user)
  end

  defp entry(measurement), do: "#body-metrics-entry-#{measurement.id}"

  # As medições dos testes têm datas fixas, fora dos 30 dias do intervalo inicial.
  defp show_all(view), do: view |> element("#body-metrics-preset-all") |> render_click()

  test "estado vazio, navegação e instruções do openScale", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/body-metrics")

    assert has_element?(view, "#body-metrics-empty")
    assert has_element?(view, ~s(#desktop-nav-body-metrics[aria-current="page"]))
    assert has_element?(view, ~s(#mobile-nav-body-metrics[href="/body-metrics/day"]))
    refute has_element?(view, "#body-metrics-preset-all")
    assert has_element?(view, ~s(#body-metrics-empty-import[href="/settings?tab=health"]))

    view |> element("#body-metrics-openscale-open") |> render_click()
    assert has_element?(view, "#body-metrics-openscale", "/api/v1/body-metrics/openscale")

    view |> element("#body-metrics-openscale-close") |> render_click()
    refute has_element?(view, "#body-metrics-openscale")
  end

  test "importa com prévia e mostra os gráficos", %{conn: conn, user: user} do
    view = upload(conn, @csv)

    assert has_element?(view, "#body-metrics-import-preview")
    assert BodyMetrics.list_measurements(user) == []

    view |> form("#body-metrics-import-form") |> render_submit()
    refute has_element?(view, "#body-metrics-import")
    assert length(BodyMetrics.list_measurements(user)) == 2

    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    show_all(view)
    refute has_element?(view, "#body-metrics-import-open")

    assert has_element?(view, "#body-metrics-masses-chart path[data-series=line]")
    assert has_element?(view, "#body-metrics-card-water")
    assert has_element?(view, "#body-metrics-card-protein")
    assert has_element?(view, "#body-metrics-legend-gap")
  end

  test "o peso só entra no gráfico em kg", %{conn: conn, user: user} do
    import!(user, @csv)
    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    show_all(view)

    assert has_element?(view, "#body-metrics-line-weight:not([disabled])")

    # Na pilha em kg o peso é o topo: aparece na lista, sem ligar e desligar.
    view |> element("#body-metrics-view-stacked") |> render_click()
    assert has_element?(view, "#body-metrics-masses-chart path[data-series=area]")
    assert has_element?(view, "#body-metrics-line-weight[disabled]")

    view |> element("#body-metrics-unit-pct") |> render_click()
    refute has_element?(view, "#body-metrics-line-weight")

    view |> element("#body-metrics-view-lines") |> render_click()
    refute has_element?(view, "#body-metrics-line-weight")

    view |> element("#body-metrics-unit-kg") |> render_click()
    view |> element("#body-metrics-line-weight") |> render_click()
    assert has_element?(view, ~s(#body-metrics-line-weight[aria-pressed="false"]))

    view |> element("#body-metrics-average-1") |> render_click()
    assert has_element?(view, ~s(#body-metrics-average-1[aria-pressed="true"]))
  end

  test "a data marcada vem do clique, da barra ou do histórico", %{conn: conn, user: user} do
    [first, last] = import!(user, @csv)
    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    show_all(view)

    hook = "QuizProjectWeb.BodyMetricsLive.Charts.PickPoint"
    assert has_element?(view, ~s(#body-metrics-masses-chart[phx-hook="#{hook}"]))
    assert has_element?(view, "#body-metrics-date", "03/03 08:00")
    assert has_element?(view, entry(last) <> " button", "Marcada")

    render_hook(view, "pick", %{"index" => 0})
    assert has_element?(view, "#body-metrics-date", "02/01 08:00")
    assert has_element?(view, entry(first) <> " button", "Marcada")
    assert has_element?(view, entry(last) <> " button", "Ver")

    view |> element("#body-metrics-slider") |> render_change(%{"pos" => "1000"})
    assert has_element?(view, "#body-metrics-date", "03/03 08:00")

    view |> element(entry(first) <> " button") |> render_click()
    assert has_element?(view, "#body-metrics-date", "02/01 08:00")

    # Índice fora do intervalo não derruba a tela.
    render_hook(view, "pick", %{"index" => 99})
    assert has_element?(view, "#body-metrics-date", "02/01 08:00")
  end

  test "painel mostra as medidas da data marcada", %{conn: conn, user: user} do
    import!(user, @csv)
    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    show_all(view)

    refute has_element?(view, "#body-metrics-panel")
    view |> element("#body-metrics-panel-open") |> render_click()

    assert has_element?(view, "#body-metrics-donut circle")
    assert has_element?(view, "#body-metrics-measure-weight", "69,0 kg")
    assert has_element?(view, "#body-metrics-measure-weight", "−1,0 kg")

    render_hook(view, "pick", %{"index" => 0})
    assert has_element?(view, "#body-metrics-measure-weight", "70,0 kg")
    assert has_element?(view, "#body-metrics-measure-weight", "±0,0 kg")

    view |> element("#body-metrics-panel-close") |> render_click()
    refute has_element?(view, "#body-metrics-panel")
  end

  test "período escolhido no calendário ou nos campos de data", %{conn: conn, user: user} do
    import!(user, @csv)
    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    show_all(view)

    view |> element("#body-metrics-preset-custom") |> render_click()
    assert has_element?(view, "#body-metrics-calendar-apply[disabled]")

    # Datas invertidas são reordenadas.
    view |> element("#body-metrics-fav-dates") |> render_click()

    view
    |> element("#body-metrics-range")
    |> render_submit(%{"from" => "2026-03-31", "to" => "2026-03-01"})

    refute has_element?(view, "#body-metrics-calendar")
    assert has_element?(view, "#body-metrics-range-desktop", "1 mar – 31 mar 2026")
    assert has_element?(view, "#body-metrics-single")
    refute has_element?(view, "#body-metrics-masses-chart")

    # Data ilegível não muda o intervalo.
    view |> element("#body-metrics-range-desktop") |> render_click()
    view |> element("#body-metrics-fav-dates") |> render_click()
    view |> element("#body-metrics-range") |> render_submit(%{"from" => "", "to" => "x"})
    assert has_element?(view, "#body-metrics-range-desktop", "1 mar – 31 mar 2026")

    # Um clique só no calendário vale como intervalo de um dia.
    view |> element("#body-metrics-day-2026-03-10") |> render_click()
    view |> element("#body-metrics-calendar-apply") |> render_click()
    assert has_element?(view, "#body-metrics-empty-range")

    view |> element("#body-metrics-preset-all") |> render_click()
    refute has_element?(view, "#body-metrics-range-desktop")
    assert has_element?(view, "#body-metrics-masses-chart")
  end

  test "a data de comparação só aparece se o período termina hoje", %{conn: conn, user: user} do
    import!(user, @csv)
    today = Date.to_iso8601(QuizProject.Priorities.Clock.today())
    open = fn query -> live(conn, ~p"/body-metrics?#{query}") end

    {:ok, past, _html} = open.(period: "custom", from: "2026-01-01", to: "2026-03-31")
    assert has_element?(past, "#body-metrics-tiles", "kg")
    refute has_element?(past, "#body-metrics-tiles", "desde")

    {:ok, current, _html} = open.(period: "custom", from: "2026-01-01", to: today)
    assert has_element?(current, "#body-metrics-tiles", "desde 02/01")
  end

  test "o gráfico leva os textos do cabeçalho de cada medição", %{conn: conn, user: user} do
    import!(user, @csv)
    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    show_all(view)

    [json] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#body-metrics-masses-chart")
      |> LazyHTML.attribute("data-points")

    assert [first, last] = Jason.decode!(json)
    assert %{"date" => "02/01 08:00", "weight" => "70,0 kg", "weight-delta" => "±0,0 kg"} = first
    assert %{"date" => "03/03 08:00", "weight" => "69,0 kg", "weight-delta" => "−1,0 kg"} = last

    # Cada texto tem onde aparecer no cabeçalho.
    # O peso e a gordura caíram: melhora. O tom acompanha o hover.
    assert %{"weight-tone" => nil} = first
    assert %{"weight-tone" => "better", "fat_mass-tone" => "better"} = last
    assert has_element?(view, ~s(#body-metrics-line-weight[data-tone="better"]))

    for key <- Map.keys(first), not String.ends_with?(key, "-tone") do
      assert has_element?(view, ~s([data-hover-scope] [data-hover="#{key}"]))
    end
  end

  test "card marca mínimo e máximo, e destaca o atual mesmo quando é um deles", %{
    conn: conn,
    user: user
  } do
    # A água termina no meio do caminho; a proteína, no máximo.
    import!(user, """
    DATE,TIME,SOURCE,WEIGHT,BODY_FAT,WATER,PROTEIN,BONE,MUSCLE
    2026-01-02,08:00:00,x,70,28,50,13,3.2,66
    2026-01-03,08:00:00,x,70,28,56,13,3.2,66
    2026-01-04,08:00:00,x,70,28,52,14,3.2,66
    """)

    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    show_all(view)
    water = "#body-metrics-card-water"
    protein = "#body-metrics-card-protein"

    assert has_element?(view, water <> " [data-ref=extreme]", "56,0")
    assert has_element?(view, water <> " [data-ref=extreme]", "50,0")
    assert has_element?(view, water <> " [data-ref=current]", "52,0")
    # No máximo, o atual não ganha linha própria: o extremo é que é destacado.
    assert has_element?(view, protein <> " [data-ref=current]", "14,0")
    assert has_element?(view, protein <> " [data-ref=extreme]", "13,0")
    refute has_element?(view, protein <> " [data-ref=extreme]", "14,0")
    refute has_element?(view, water, "false")

    # Água e proteína subiram: melhora. Gordura subcutânea sem mudança: neutro.
    assert has_element?(view, water <> ~s([data-tone="better"]))
    assert has_element?(view, protein <> ~s([data-tone="better"]))
    refute has_element?(view, "#body-metrics-card-subcutaneous_fat[data-tone]")
  end

  test "diferença que arredonda para zero não sai com sinal negativo", %{conn: conn, user: user} do
    import!(user, """
    DATE,TIME,SOURCE,WEIGHT,BODY_FAT,WATER,PROTEIN,BONE,MUSCLE
    2026-01-02,08:00:00,x,70.02,28,52,14,3.2,66
    2026-01-03,08:00:00,x,70.00,28,52,14,3.2,66
    """)

    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    show_all(view)
    view |> element("#body-metrics-panel-open") |> render_click()

    assert has_element?(view, "#body-metrics-measure-weight", "±0,0 kg")
  end

  test "o intervalo inicial são os últimos 30 dias", %{conn: conn, user: user} do
    today = QuizProject.Priorities.Clock.today()

    [old, recent] =
      import!(user, """
      DATE,TIME,SOURCE,WEIGHT,BODY_FAT,WATER,PROTEIN,BONE,MUSCLE
      #{Date.add(today, -30)},08:00:00,x,70,28,52,14,3.2,66
      #{Date.add(today, -29)},08:00:00,x,69,27,53,14,3.2,67
      """)

    {:ok, view, _html} = live(conn, ~p"/body-metrics")

    assert has_element?(view, ~s(#body-metrics-preset-30[aria-pressed="true"]))
    assert has_element?(view, entry(recent))
    refute has_element?(view, entry(old))
  end

  test "no celular as seções abrem e fecham", %{conn: conn, user: user} do
    import!(user, @csv)
    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    show_all(view)

    assert has_element?(view, ~s(#body-metrics-section-masses[aria-expanded="true"]))
    assert has_element?(view, ~s(#body-metrics-section-body[aria-expanded="false"]))

    view |> element("#body-metrics-section-body") |> render_click()
    assert has_element?(view, ~s(#body-metrics-section-body[aria-expanded="true"]))
  end

  test "arquivo inválido mostra o erro e não libera a importação", %{conn: conn} do
    view = upload(conn, "a,b\n1,2\n")

    assert has_element?(view, "#body-metrics-import-error")
    assert has_element?(view, "#body-metrics-import-confirm[disabled]")
  end

  test "não mostra medições de outro usuário", %{conn: conn} do
    other = register!()
    {:ok, preview} = BodyMetrics.preview_import(other, @csv)
    {:ok, 2} = BodyMetrics.import_measurements(other, preview)

    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    assert has_element?(view, "#body-metrics-empty")
  end
end
