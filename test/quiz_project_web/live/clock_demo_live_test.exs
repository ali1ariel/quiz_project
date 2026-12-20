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

  describe "som" do
    setup %{user: user} do
      {:ok, clock} =
        Clocks.create_clock("user:#{user.id}", %{mode: :countdown, duration_ms: 60_000})

      %{clock: clock}
    end

    test "padrão: som de cronômetro e contagem ligada, no display", %{conn: conn, clock: clock} do
      {:ok, view, _html} = live(conn, ~p"/clocks/#{clock.id}")

      assert has_element?(view, ~s(#clock-display[data-alert-sound="software-interface-start"]))
      assert has_element?(view, ~s(#clock-display[data-countdown-sound="correct-answer-tone"]))
      assert has_element?(view, ~s(#clock-sound-form #sound-box-#{clock.id} #sound-#{clock.id}))
      assert has_element?(view, ~s(#countdown-#{clock.id}[aria-pressed="false"]))
    end

    test "escolher um som grava e vai para o display", %{conn: conn, clock: clock} do
      {:ok, view, _html} = live(conn, ~p"/clocks/#{clock.id}")

      view |> form("#clock-sound-form", clock: %{sound: "bell"}) |> render_change()

      assert has_element?(view, ~s(#clock-display[data-alert-sound="bell"]))
      assert {:ok, %{sound: "bell"}} = Clocks.get_clock(clock.id)

      view |> element("#sound-play-#{clock.id}") |> render_click()
      assert_push_event(view, "play_sound", %{id: "bell"})
    end

    test "sem som: o display não recebe som e o Ouvir fica desativado", %{
      conn: conn,
      clock: clock
    } do
      {:ok, view, _html} = live(conn, ~p"/clocks/#{clock.id}")

      view |> form("#clock-sound-form", clock: %{sound: "none"}) |> render_change()

      refute has_element?(view, "#clock-display[data-alert-sound]")
      assert has_element?(view, "#sound-play-#{clock.id}[disabled]")

      render_hook(view, "preview_sound", %{"id" => clock.id})
      refute_push_event(view, "play_sound", _payload)
    end

    test "mudo da contagem tira só o bip; Padrão volta ao som de cronômetro", %{
      conn: conn,
      clock: clock
    } do
      {:ok, view, _html} = live(conn, ~p"/clocks/#{clock.id}")

      view |> form("#clock-sound-form", clock: %{sound: "bell"}) |> render_change()
      view |> element("#countdown-#{clock.id}") |> render_click()

      refute has_element?(view, "#clock-display[data-countdown-sound]")
      assert has_element?(view, ~s(#clock-display[data-alert-sound="bell"]))
      assert has_element?(view, ~s(#countdown-#{clock.id}[aria-pressed="true"]))

      view |> form("#clock-sound-form", clock: %{sound: ""}) |> render_change()
      assert has_element?(view, ~s(#clock-display[data-alert-sound="software-interface-start"]))
    end

    test "outro dispositivo inscrito recebe a mudança de som", %{conn: conn, clock: clock} do
      {:ok, one, _html} = live(conn, ~p"/clocks/#{clock.id}")
      {:ok, two, _html} = live(conn, ~p"/clocks/#{clock.id}")

      one |> form("#clock-sound-form", clock: %{sound: "happy-bells"}) |> render_change()

      assert render(two) =~ ~s(data-alert-sound="happy-bells")
    end

    test "quem não é o dono não vê o controle de som nem consegue mudá-lo", %{conn: conn} do
      {:ok, other} = Clocks.create_clock("user:outro", %{mode: :countdown, duration_ms: 60_000})
      {:ok, view, _html} = live(conn, ~p"/clocks/#{other.id}")

      refute has_element?(view, "#clock-sound-form")

      render_hook(view, "update_sound", %{"clock" => %{"sound" => "bell"}})
      assert {:ok, %{sound: "software-interface-start"}} = Clocks.get_clock(other.id)
    end
  end
end
