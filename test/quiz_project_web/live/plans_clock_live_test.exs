defmodule QuizProjectWeb.PlansClockLiveTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias QuizProject.Clocks

  setup :register_and_log_in_user

  defp owner(user), do: "user:#{user.id}"

  test "a aba abre direto no cronômetro, configurável e pronto para iniciar", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")

    assert has_element?(view, "#tab-clocks[aria-current=page]")
    assert has_element?(view, "#clock-form")
    assert has_element?(view, "#clock-start")
    assert has_element?(view, "#clock-status", "Pronto")
    assert has_element?(view, "#clock-duration[value='05:00']")
    refute has_element?(view, "#plan-new")
    refute has_element?(view, "#items")
  end

  test "só existe um cronômetro por usuário, mesmo abrindo a aba duas vezes", %{
    conn: conn,
    user: user
  } do
    {:ok, _view, _html} = live(conn, ~p"/plans?tab=clocks")
    {:ok, _view, _html} = live(conn, ~p"/plans?tab=clocks")

    assert [_only] = Clocks.list_clocks(owner(user))
  end

  test "configurar: modo, duração, cor, nome e som são gravados", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")

    view
    |> form("#clock-form", clock: %{name: "Estudo", duration: "1:30", sound: "bell"})
    |> render_change()

    view |> element("#color-clock-green") |> render_click()

    assert {:ok, %{name: "Estudo", duration_ms: 90_000, sound: "bell", color: "green"}} =
             user |> owner() |> Clocks.current()

    assert has_element?(view, "#clock-title", "Estudo")

    view |> element("#clock-mode-countup") |> render_click()
    assert has_element?(view, "#clock-duration[value='']")
    assert {:ok, %{mode: :countup, duration_ms: nil}} = user |> owner() |> Clocks.current()
  end

  test "duração inválida mostra o erro e não grava", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")

    view |> form("#clock-form", clock: %{duration: "1:xx"}) |> render_change()

    assert has_element?(view, "#clock-duration-error")
    assert {:ok, %{duration_ms: 300_000}} = user |> owner() |> Clocks.current()
  end

  test "iniciar troca a configuração pelo resumo; pausar, retomar e parar", %{
    conn: conn,
    user: user
  } do
    {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")

    view |> element("#clock-start") |> render_click()
    assert has_element?(view, "#clock-status", "Rodando")
    assert has_element?(view, "#clock-summary")
    refute has_element?(view, "#clock-form")
    assert has_element?(view, "#clock-screen[data-status=running]")

    view |> element("#clock-toggle") |> render_click()
    assert has_element?(view, "#clock-status", "Pausado")

    view |> element("#clock-toggle") |> render_click()
    assert has_element?(view, "#clock-status", "Rodando")

    view |> element("#clock-edit") |> render_click()
    assert has_element?(view, "#clock-form")
    assert {:ok, %{status: :idle}} = user |> owner() |> Clocks.current()
  end

  test "outro aparelho que dá play ou pause muda a tela ao vivo", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")
    {:ok, %{id: id}} = user |> owner() |> Clocks.current()

    {:ok, _} = Clocks.play(id)
    assert has_element?(view, "#clock-screen[data-status=running]")
    assert has_element?(view, "#clock-summary")

    {:ok, _} = Clocks.pause(id)
    assert has_element?(view, "#clock-status", "Pausado")
  end

  test "um aparelho abrindo depois já vê o cronômetro rodando", %{conn: conn, user: user} do
    {:ok, %{id: id}} = user |> owner() |> Clocks.current()
    {:ok, _} = Clocks.play(id)

    {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")

    assert has_element?(view, "#clock-status", "Rodando")
    assert has_element?(view, "#clock-controls")
  end

  test "countdown vencido vira finalizado e dá para iniciar de novo", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")
    {:ok, %{id: id}} = user |> owner() |> Clocks.current()
    {:ok, _} = Clocks.configure(id, %{duration_ms: 1_000})

    past = DateTime.add(DateTime.utc_now(), -5, :second)
    {:ok, _} = Clocks.play(id, now: past)

    # O hook do navegador avisa que chegou a zero; o servidor persiste o fim.
    render_hook(view, "sync_clock", %{})

    assert has_element?(view, "#clock-status", "Finalizado")
    assert has_element?(view, "#clock-restart")

    view |> element("#clock-restart") |> render_click()
    assert has_element?(view, "#clock-status", "Rodando")
  end

  test "modo foco abre e fecha só com o cronômetro em andamento", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")

    refute has_element?(view, "#clock-focus-open")
    view |> element("#clock-start") |> render_click()

    view |> element("#clock-focus-open") |> render_click()
    assert has_element?(view, "#clock-focus")

    view |> element("#clock-focus-close") |> render_click()
    refute has_element?(view, "#clock-focus")
  end

  describe "histórico" do
    test "o botão fica na configuração e no resumo, e o modal abre vazio e fecha", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")

      assert has_element?(view, "#clock-config #clock-history-open")
      refute has_element?(view, "#clock-history")

      view |> element("#clock-history-open") |> render_click()
      assert has_element?(view, "#clock-history")
      assert has_element?(view, "#clock-history-empty")

      view |> element("#clock-history-close") |> render_click()
      refute has_element?(view, "#clock-history")

      view |> element("#clock-start") |> render_click()
      assert has_element?(view, "#clock-summary #clock-history-open")
    end

    test "execução iniciada aparece como ainda não concluída; ao parar vira parada", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")
      view |> element("#clock-start") |> render_click()
      view |> element("#clock-history-open") |> render_click()

      assert has_element?(view, "#clock-history-list li", "Ainda não concluído")

      view |> element("#clock-history-close") |> render_click()
      view |> element("#clock-reset") |> render_click()
      view |> element("#clock-history-open") |> render_click()

      assert has_element?(view, "#clock-history-list li", "Parado em")
      refute has_element?(view, "#clock-history-list li", "Ainda não concluído")
    end

    test "countdown vencido aparece como concluído", %{conn: conn, user: user} do
      {:ok, clock} = Clocks.current(owner(user))
      {:ok, _} = Clocks.configure(clock.id, %{name: "Foco", duration_ms: 1_000})
      {:ok, _} = Clocks.play(clock.id, now: DateTime.add(DateTime.utc_now(), -5, :second))

      {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")
      view |> element("#clock-history-open") |> render_click()

      assert has_element?(view, "#clock-history-list li", "Foco")
      assert has_element?(view, "#clock-history-list li", "Concluído · 00:01")
    end

    test "só mostra as execuções do próprio usuário", %{conn: conn} do
      {:ok, other} = Clocks.current("user:outra-pessoa")
      {:ok, _} = Clocks.play(other.id)

      {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")
      view |> element("#clock-history-open") |> render_click()

      refute has_element?(view, "#clock-history-list li:not(#clock-history-empty)")
    end
  end

  test "as rotas antigas redirecionam para a aba", %{conn: conn} do
    assert redirected_to(get(conn, "/clocks")) == "/plans?tab=clocks"
    assert redirected_to(get(conn, "/clocks/#{Ecto.UUID.generate()}")) == "/plans?tab=clocks"
  end
end
