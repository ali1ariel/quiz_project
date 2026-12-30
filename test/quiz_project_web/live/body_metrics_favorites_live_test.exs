defmodule QuizProjectWeb.BodyMetricsFavoritesLiveTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias QuizProject.BodyMetrics
  alias QuizProject.Priorities.Clock

  setup :register_and_log_in_user

  defp favorite!(user, name, from, to \\ nil) do
    {:ok, favorite} =
      BodyMetrics.save_favorite_period(user, %{name: name, starts_on: from, ends_on: to})

    favorite
  end

  defp open_editor(view) do
    view |> element("#body-metrics-preset-custom") |> render_click()
    view |> element("#body-metrics-fav-new") |> render_click()
  end

  defp submit(view, params, save) do
    view |> element("#body-metrics-range") |> render_submit(Map.put(params, "save", save))
  end

  test "salva um intervalo entre datas e o reabre em outra aba", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/body-metrics/sleep")
    open_editor(view)
    submit(view, %{"from" => "2026-03-31", "to" => "2026-03-01", "name" => "Viagem"}, "1")

    assert_patched(
      view,
      ~p"/body-metrics/sleep?#{[period: "custom", from: "2026-03-01", to: "2026-03-31"]}"
    )

    assert [%{id: id, name: "Viagem", starts_on: ~D[2026-03-01], ends_on: ~D[2026-03-31]}] =
             BodyMetrics.list_favorite_periods(user)

    {:ok, body, _html} = live(conn, ~p"/body-metrics/day")
    body |> element("#body-metrics-preset-custom") |> render_click()
    body |> element("#body-metrics-sheet-fav-#{id}") |> render_click()

    assert_patched(
      body,
      ~p"/body-metrics/day?#{[period: "custom", from: "2026-03-01", to: "2026-03-31"]}"
    )
  end

  test "desde uma data não grava o fim e ganha nome quando falta", %{conn: conn, user: user} do
    from = Date.add(Clock.today(), -9)

    {:ok, view, _html} = live(conn, ~p"/body-metrics/day")
    open_editor(view)
    view |> element("#body-metrics-sheet-mode-since") |> render_click()
    refute has_element?(view, "#body-metrics-to")

    view |> element("#body-metrics-range") |> render_change(%{"from" => Date.to_iso8601(from)})
    assert has_element?(view, "#body-metrics-sheet-summary", "10 dias até hoje")

    submit(view, %{}, "1")
    assert_patched(view, ~p"/body-metrics/day?#{[period: "since", from: Date.to_iso8601(from)]}")

    assert [%{name: name, ends_on: nil}] = BodyMetrics.list_favorite_periods(user)
    assert name =~ "desde"
  end

  test "aplicar sem salvar não cria favorito", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/body-metrics/day")
    open_editor(view)
    submit(view, %{"from" => "2026-03-01", "to" => "2026-03-02"}, "0")

    assert_patched(
      view,
      ~p"/body-metrics/day?#{[period: "custom", from: "2026-03-01", to: "2026-03-02"]}"
    )

    assert BodyMetrics.list_favorite_periods(user) == []
  end

  test "início no futuro não aplica nem salva", %{conn: conn, user: user} do
    tomorrow = Clock.today() |> Date.add(1) |> Date.to_iso8601()

    {:ok, view, _html} = live(conn, ~p"/body-metrics/day")
    open_editor(view)
    view |> element("#body-metrics-sheet-mode-since") |> render_click()
    submit(view, %{"from" => tomorrow}, "1")

    assert has_element?(view, "#body-metrics-range")
    assert BodyMetrics.list_favorite_periods(user) == []
  end

  test "edita e exclui um favorito", %{conn: conn, user: user} do
    favorite = favorite!(user, "Treino", ~D[2026-03-01], ~D[2026-03-10])

    {:ok, view, _html} = live(conn, ~p"/body-metrics/day")
    view |> element("#body-metrics-preset-custom") |> render_click()
    view |> element("#body-metrics-fav-manage") |> render_click()
    view |> element("#body-metrics-sheet-fav-edit-#{favorite.id}") |> render_click()
    submit(view, %{"name" => "Força"}, "1")

    assert [%{name: "Força", starts_on: ~D[2026-03-01]}] = BodyMetrics.list_favorite_periods(user)

    view |> element("#body-metrics-preset-custom") |> render_click()
    view |> element("#body-metrics-calendar-manage") |> render_click()
    view |> element("#body-metrics-fav-delete-#{favorite.id}") |> render_click()
    assert BodyMetrics.list_favorite_periods(user) == []
  end

  test "favorito de outra pessoa não aparece nem é alterado", %{conn: conn, user: user} do
    {:ok, other} =
      QuizProject.Accounts.register_user(
        %{email: "outra#{System.unique_integer([:positive])}@teste.com", password: "senha12345"},
        authorize?: false
      )

    theirs = favorite!(other, "Alheio", ~D[2026-03-01])

    assert {:error, :not_found} = BodyMetrics.delete_favorite_period(user, theirs.id)

    assert {:error, :not_found} =
             BodyMetrics.save_favorite_period(user, %{name: "Meu"}, theirs.id)

    {:ok, view, _html} = live(conn, ~p"/body-metrics/day")
    view |> element("#body-metrics-preset-custom") |> render_click()
    refute has_element?(view, "#body-metrics-sheet-fav-#{theirs.id}")
  end

  test "endereço com início no futuro é ignorado", %{conn: conn} do
    tomorrow = Clock.today() |> Date.add(1) |> Date.to_iso8601()
    {:ok, view, _html} = live(conn, ~p"/body-metrics?period=since&from=#{tomorrow}")

    refute has_element?(view, "#body-metrics-range-desktop")
  end
end
