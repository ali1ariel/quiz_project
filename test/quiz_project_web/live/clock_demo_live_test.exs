defmodule QuizProjectWeb.ClockDemoLiveTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias QuizProject.Clocks

  setup :register_and_log_in_user

  test "index cria countdown e navega para o display", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/clocks")

    assert has_element?(view, "#clock-create-form")
    assert has_element?(view, "#clocks-empty")

    {:ok, show, _html} =
      view
      |> form("#clock-create-form", clock: %{mode: "countdown", duration_seconds: "90"})
      |> render_submit()
      |> follow_redirect(conn)

    assert has_element?(show, "#clock-display")
    assert has_element?(show, "#clock-play")
    assert has_element?(show, "#clock-pause")
    assert has_element?(show, "#clock-reset")
  end

  test "play e pause atualizam o status no display", %{conn: conn, user: user} do
    {:ok, clock} =
      Clocks.create_clock("user:#{user.id}", %{mode: :countdown, duration_ms: 60_000})

    {:ok, view, _html} = live(conn, ~p"/clocks/#{clock.id}")

    assert has_element?(view, "#clock-status", "Parado")

    view |> element("#clock-play") |> render_click()
    assert has_element?(view, "#clock-status", "Rodando")
    assert has_element?(view, "#clock-display[data-status=running]")

    view |> element("#clock-pause") |> render_click()
    assert has_element?(view, "#clock-status", "Pausado")
    assert has_element?(view, "#clock-display[data-status=paused]")

    view |> element("#clock-reset") |> render_click()
    assert has_element?(view, "#clock-status", "Parado")
  end

  test "pause em uma view reflete na outra inscrita no mesmo id", %{conn: conn, user: user} do
    {:ok, clock} =
      Clocks.create_clock("user:#{user.id}", %{mode: :countdown, duration_ms: 60_000})

    {:ok, view_a, _html} = live(conn, ~p"/clocks/#{clock.id}")
    {:ok, view_b, _html} = live(conn, ~p"/clocks/#{clock.id}")

    view_a |> element("#clock-play") |> render_click()
    assert has_element?(view_b, "#clock-status", "Rodando")

    view_a |> element("#clock-pause") |> render_click()
    assert has_element?(view_b, "#clock-status", "Pausado")
    assert has_element?(view_b, "#clock-display[data-status=paused]")
  end
end
