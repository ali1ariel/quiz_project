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

  defp upload(view, content) do
    view |> element("#body-metrics-import-open") |> render_click()

    view
    |> file_input("#body-metrics-import-form", :csv, [
      %{name: "m.csv", content: content, type: "text/csv"}
    ])
    |> render_upload("m.csv")
  end

  defp register! do
    {:ok, user} =
      QuizProject.Accounts.register_user(
        %{email: "saude#{System.unique_integer([:positive])}@teste.com", password: "senha12345"},
        authorize?: false
      )

    user
  end

  test "estado vazio e navegação", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/body-metrics")

    assert has_element?(view, "#body-metrics-empty")
    assert has_element?(view, ~s(#desktop-nav-body-metrics[aria-current="page"]))
    assert has_element?(view, ~s(#mobile-nav-body-metrics[href="/body-metrics"]))
  end

  test "importa com prévia e mostra os gráficos", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    upload(view, @csv)

    assert has_element?(view, "#body-metrics-import-preview")
    assert BodyMetrics.list_measurements(user) == []

    view |> form("#body-metrics-import-form") |> render_submit()

    assert length(BodyMetrics.list_measurements(user)) == 2
    assert has_element?(view, "#body-metrics-masses-chart path[data-series=line]")
    assert has_element?(view, "#body-metrics-line-weight")
    assert has_element?(view, "#body-metrics-card-water")
    assert has_element?(view, "#body-metrics-legend-gap")
    assert has_element?(view, "#body-metrics-card-protein")
    refute has_element?(view, "#body-metrics-composition-chart")
    refute has_element?(view, "#body-metrics-import")

    view |> element("#body-metrics-view-stacked") |> render_click()
    assert has_element?(view, "#body-metrics-masses-chart path[data-series=area]")
    refute has_element?(view, "#body-metrics-line-weight")

    view |> element("#body-metrics-unit-pct") |> render_click()
    view |> element("#body-metrics-view-lines") |> render_click()
    refute has_element?(view, "#body-metrics-line-weight")
    view |> element("#body-metrics-unit-kg") |> render_click()

    view |> element("#body-metrics-line-weight") |> render_click()
    view |> element("#body-metrics-slider-masses") |> render_change(%{"index" => "0"})
    render_hook(view, "pick", %{"x" => 1000})

    [first | _] = BodyMetrics.list_measurements(user)
    entry = "#body-metrics-entry-#{first.id}"
    view |> element(entry <> " button") |> render_click()
    assert has_element?(view, entry <> " dl")
    view |> element(entry <> " button") |> render_click()
    refute has_element?(view, entry <> " dl")

    view |> element("#body-metrics-average") |> render_click()
    view |> element("#body-metrics-preset-7") |> render_click()
    refute has_element?(view, "#body-metrics-masses-chart")
  end

  test "arquivo inválido mostra o erro e não libera a importação", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/body-metrics")
    upload(view, "a,b\n1,2\n")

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
