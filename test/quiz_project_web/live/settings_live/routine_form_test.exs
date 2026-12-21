defmodule QuizProjectWeb.SettingsLive.RoutineFormTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuizProject.PlanFixtures

  alias QuizProject.Plans
  alias QuizProject.Routines

  setup :register_and_log_in_user

  describe "aba Rotinas em Configurações" do
    test "lista as rotinas do usuário e leva ao cadastro", %{conn: conn, user: user} do
      {:ok, rotina} = Routines.create_routine(user, %{name: "Dia de trabalho"})

      {:ok, view, _html} = live(conn, ~p"/settings?tab=routines")

      assert has_element?(view, "#settings-tab-routines")
      assert has_element?(view, "#routine-#{rotina.id}", "Dia de trabalho")
      assert has_element?(view, "#new-routine")
      assert has_element?(view, "#edit-routine-#{rotina.id}")
    end

    test "vazio mostra o convite para criar", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/settings?tab=routines")

      assert has_element?(view, "#routines-empty")
    end
  end

  describe "cadastro" do
    test "cria a rotina e volta para a listagem", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/settings/routines/new")

      assert {:error, {:live_redirect, %{to: to}}} =
               view
               |> form("#routine-form",
                 routine: %{name: "Estudo", instructions: "Ler e fazer quiz"}
               )
               |> render_submit()

      assert [%{name: "Estudo"}] = Routines.list_routines(user)
      assert to == "/settings?tab=routines"
    end

    test "associações adicionadas na tela de nova rotina são gravadas junto", %{
      conn: conn,
      user: user
    } do
      {:ok, plano} = Plans.create_plan("user:#{user.id}", %{name: "Pomodoro", tree: hiit_tree()})
      {:ok, view, _html} = live(conn, ~p"/settings/routines/new")

      assert has_element?(view, "#association-form")
      assert has_element?(view, "#routine-associations-empty")

      view
      |> form("#association-form",
        association: %{type: "plan", target_id: plano.id, description: "criar pomodoros"}
      )
      |> render_submit()

      view
      |> form("#association-form",
        association: %{type: "book", target_id: "", description: "livro a ser lido"}
      )
      |> render_submit()

      assert has_element?(view, "#routine-association-list", "Pomodoro")
      assert has_element?(view, "#routine-association-list", "espaço aberto")
      assert Routines.list_routines(user) == []

      assert {:error, {:live_redirect, %{to: "/settings?tab=routines"}}} =
               view
               |> form("#routine-form", routine: %{name: "Dia de trabalho", instructions: ""})
               |> render_submit()

      assert [%{associations: [primeira, segunda]}] = Routines.list_routines(user)
      assert primeira.type == :plan and primeira.plan_id == plano.id
      assert segunda.type == :book and is_nil(segunda.material_id)
    end

    test "remove uma associação provisória antes de salvar", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/settings/routines/new")

      view
      |> form("#association-form",
        association: %{type: "book", target_id: "", description: "livro a ser lido"}
      )
      |> render_submit()

      view
      |> element("#routine-association-list button[id^='remove-association-']")
      |> render_click()

      assert has_element?(view, "#routine-associations-empty")
    end

    test "descrição vazia não entra na lista provisória", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/settings/routines/new")

      view
      |> form("#association-form",
        association: %{type: "book", target_id: "", description: "  "}
      )
      |> render_submit()

      assert has_element?(view, "#routine-associations-empty")
    end

    test "rotina de outro usuário não abre", %{conn: conn} do
      {:ok, outro} =
        QuizProject.Accounts.register_user(
          %{email: "outro@teste.com", password: "senha12345"},
          authorize?: false
        )

      {:ok, alheia} = Routines.create_routine(outro, %{name: "Alheia"})

      assert {:error, {:live_redirect, %{to: "/settings?tab=routines"}}} =
               live(conn, ~p"/settings/routines/#{alheia.id}/edit")
    end
  end

  describe "associações" do
    setup %{user: user} do
      {:ok, rotina} = Routines.create_routine(user, %{name: "Dia de trabalho"})
      {:ok, plano} = Plans.create_plan("user:#{user.id}", %{name: "Pomodoro", tree: hiit_tree()})
      %{rotina: rotina, plano: plano}
    end

    test "adiciona com alvo e remove", %{conn: conn, user: user, rotina: rotina, plano: plano} do
      {:ok, view, _html} = live(conn, ~p"/settings/routines/#{rotina.id}/edit")
      assert has_element?(view, "#routine-associations-empty")

      view
      |> form("#association-form",
        association: %{type: "plan", target_id: plano.id, description: "criar pomodoros"}
      )
      |> render_submit()

      assert has_element?(view, "#routine-association-list", "Pomodoro")
      assert has_element?(view, "#routine-association-list", "criar pomodoros")

      {:ok, rotina} = Routines.get_routine(rotina.id, user)
      [associacao] = rotina.associations

      view |> element("#remove-association-#{associacao.id}") |> render_click()

      assert has_element?(view, "#routine-associations-empty")
    end

    test "sem alvo vira espaço aberto", %{conn: conn, rotina: rotina} do
      {:ok, view, _html} = live(conn, ~p"/settings/routines/#{rotina.id}/edit")

      view
      |> form("#association-form",
        association: %{type: "plan", target_id: "", description: "plano do dia"}
      )
      |> render_submit()

      assert has_element?(view, "#routine-association-list", "espaço aberto")
    end

    test "trocar o tipo troca as opções de alvo", %{conn: conn, rotina: rotina} do
      {:ok, view, _html} = live(conn, ~p"/settings/routines/#{rotina.id}/edit")

      assert has_element?(
               view,
               "#association-form select[name='association[target_id]'] option",
               "Pomodoro"
             )

      view
      |> form("#association-form", association: %{type: "book"})
      |> render_change()

      refute has_element?(
               view,
               "#association-form select[name='association[target_id]'] option",
               "Pomodoro"
             )
    end

    test "salvar a edição volta para a listagem", %{conn: conn, user: user, rotina: rotina} do
      {:ok, view, _html} = live(conn, ~p"/settings/routines/#{rotina.id}/edit")

      assert {:error, {:live_redirect, %{to: "/settings?tab=routines"}}} =
               view
               |> form("#routine-form", routine: %{name: "Renomeada", instructions: "x"})
               |> render_submit()

      assert [%{name: "Renomeada"}] = Routines.list_routines(user)
    end

    test "apagar a rotina volta para a lista", %{conn: conn, user: user, rotina: rotina} do
      {:ok, view, _html} = live(conn, ~p"/settings/routines/#{rotina.id}/edit")

      assert {:error, {:live_redirect, %{to: "/settings?tab=routines"}}} =
               view |> element("#delete-routine") |> render_click()

      assert Routines.list_routines(user) == []
    end
  end
end
