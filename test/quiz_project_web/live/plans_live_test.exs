defmodule QuizProjectWeb.PlansLiveTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuizProject.PlanFixtures

  alias QuizProject.Plans

  setup :register_and_log_in_user

  defp plan_for(user, attrs \\ %{}) do
    {:ok, plan} =
      Plans.create_plan(
        "user:#{user.id}",
        Map.merge(%{name: "HIIT curto", description: "Treino curto", tree: hiit_tree()}, attrs)
      )

    plan
  end

  describe "lista" do
    test "estado vazio e link para criar", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans")

      assert has_element?(view, "#plans-empty")
      assert has_element?(view, "#plan-new")
    end

    test "mostra o plano com total", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans")

      assert has_element?(view, "#plans-#{plan.id}", "HIIT curto")
      assert has_element?(view, "#plans-#{plan.id}", "7:00")
    end
  end

  describe "visualização" do
    test "só leitura: sem controles de edição, só o botão de editar", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}")

      assert has_element?(view, "#plan-title", "HIIT curto")
      assert has_element?(view, "#plan-description", "Treino curto")
      assert has_element?(view, "#plan-total", "7:00")
      assert has_element?(view, "#plan-edit")
      assert has_element?(view, "#node-foco")

      refute has_element?(view, "[phx-click=repeat]")
      refute has_element?(view, "[phx-click=add_timer]")
      refute has_element?(view, "[phx-click=add_block]")
      refute has_element?(view, "[id^=menu-button-]")
      refute has_element?(view, "#plan-tree input")
    end

    test "troca a visão da linha do tempo", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}")

      assert has_element?(view, "#timeline-seg-10")

      view |> element("#timeline-view-by_set") |> render_click()

      assert has_element?(view, "#timeline-seg-5")
      refute has_element?(view, "#timeline-seg-6")
    end

    test "recolhe e expande um bloco", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}")

      assert has_element?(view, "#node-foco")
      view |> element("#toggle-tabata") |> render_click()
      refute has_element?(view, "#node-foco")
      view |> element("#toggle-tabata") |> render_click()
      assert has_element?(view, "#node-foco")
    end

    test "plano de outro usuário redireciona para a lista", %{conn: conn} do
      {:ok, plan} = Plans.create_plan("user:outro", %{name: "Alheio", tree: hiit_tree()})

      assert {:error, {:live_redirect, %{to: "/plans"}}} = live(conn, ~p"/plans/#{plan.id}")
    end
  end

  describe "edição" do
    test "cria um plano do zero e cai na visualização", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans/new")

      assert has_element?(view, "#plan-tree-empty")

      view |> element("#add-timer-root") |> render_click()
      assert has_element?(view, "[id^=mode-]")

      view
      |> form("#plan-form", plan: %{name: "Meu plano", description: ""})
      |> render_change()

      assert has_element?(view, "#timeline-bar")

      {:ok, show, _html} =
        view |> form("#plan-form") |> render_submit() |> follow_redirect(conn)

      assert has_element?(show, "#plan-title", "Meu plano")
    end

    test "salvar sem nome mostra erro e fica na tela", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans/new")
      view |> element("#add-timer-root") |> render_click()

      html = view |> form("#plan-form") |> render_submit()

      assert html =~ "Dê um nome"
      assert has_element?(view, "#plan-edit")
    end

    test "repetição de qualquer bloco sobe e desce e atualiza o total", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      assert has_element?(view, "#plan-total", "7:00")

      view |> element("#repeat-inc-tabata") |> render_click()
      assert has_element?(view, "#repeat-tabata", "2")
      assert has_element?(view, "#plan-total", "12:00")

      view |> element("#repeat-dec-tabata") |> render_click()
      view |> element("#repeat-dec-tabata") |> render_click()
      assert has_element?(view, "#repeat-tabata", "1")
    end

    test "envolver em bloco pelo menu ⋯ cria bloco ×1 com o cronômetro dentro", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view |> element("#wrap-descanso") |> render_click()

      assert has_element?(view, "#plan-tree [id^=repeat-]", "1")
      assert has_element?(view, "#node-descanso")
      assert has_element?(view, "#plan-total", "7:00")
    end

    test "editar a duração do cronômetro selecionado atualiza a linha do tempo", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view |> element("#select-descanso") |> render_click()
      assert has_element?(view, "#timeline-selection", "Descanso selecionado: 1 ocorrência")

      view
      |> form("#plan-form", nodes: %{"descanso" => %{"duration" => "1:00"}})
      |> render_change()

      assert has_element?(view, "#plan-total", "6:00")

      view
      |> form("#plan-form", nodes: %{"descanso" => %{"duration" => "abc"}})
      |> render_change()

      assert has_element?(view, "#duration-error-descanso")
      assert has_element?(view, "#plan-total", "6:00")
    end

    test "tipo não é escolhível: o campo de modo fica desabilitado", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view |> element("#select-descanso") |> render_click()
      assert has_element?(view, "#mode-descanso[disabled]")
    end

    test "plano de outro usuário não abre para edição", %{conn: conn} do
      {:ok, plan} = Plans.create_plan("user:outro", %{name: "Alheio", tree: hiit_tree()})

      assert {:error, {:live_redirect, %{to: "/plans"}}} = live(conn, ~p"/plans/#{plan.id}/edit")
    end
  end

  describe "sons de alerta" do
    defp plan_saved(plan), do: elem(Plans.get_plan(plan.id), 1)

    test "cronômetro selecionado tem o seletor; escolher e salvar grava no próprio nó", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      refute has_element?(view, "#sound-foco")
      view |> element("#select-foco") |> render_click()

      # Ícone de som ao lado de Remover/Pronto; o seletor abre ali (JS.toggle).
      assert has_element?(view, ~s(#node-foco #sound-toggle-foco[aria-expanded="false"]))
      assert has_element?(view, "#node-foco #sound-box-foco #sound-foco")
      assert has_element?(view, "#sound-box-foco #sound-play-foco")

      view |> form("#plan-form", nodes: %{"foco" => %{"sound" => "bell"}}) |> render_change()
      assert has_element?(view, ~s(#sound-foco option[selected][value="bell"]))

      view |> form("#plan-form") |> render_submit()

      tree = plan_saved(plan).tree
      assert QuizProject.Plans.Tree.find(tree, "foco")["sound"] == "bell"
      refute Map.has_key?(QuizProject.Plans.Tree.find(tree, "pausa"), "sound")
    end

    test "voltar para Padrão remove o som do nó", %{conn: conn, user: user} do
      tree = QuizProject.Plans.Tree.put_field(hiit_tree(), "foco", "sound", "bell")
      plan = plan_for(user, %{tree: tree})
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view |> element("#select-foco") |> render_click()
      assert has_element?(view, ~s(#sound-foco option[selected][value="bell"]))

      view |> form("#plan-form", nodes: %{"foco" => %{"sound" => ""}}) |> render_change()
      view |> form("#plan-form") |> render_submit()

      refute Map.has_key?(QuizProject.Plans.Tree.find(plan_saved(plan).tree, "foco"), "sound")
    end

    test "bloco tem o ícone de som na linha de adicionar e grava no próprio bloco", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      assert has_element?(view, "#node-serie #sound-toggle-serie")
      assert has_element?(view, "#node-serie #sound-box-serie #sound-serie")
      assert has_element?(view, "#node-tabata #sound-box-tabata #sound-tabata")
      refute has_element?(view, "#menu-serie #sound-serie")

      view
      |> form("#plan-form", nodes: %{"serie" => %{"sound" => "happy-bells"}})
      |> render_change()

      view |> form("#plan-form") |> render_submit()

      tree = plan_saved(plan).tree
      assert QuizProject.Plans.Tree.find(tree, "serie")["sound"] == "happy-bells"
      refute Map.has_key?(QuizProject.Plans.Tree.find(tree, "tabata"), "sound")
    end

    test "som do fim do plano fica na linha de adicionar da raiz e é guardado no plano", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      assert has_element?(view, "#plan-tree #sound-toggle-plan")
      assert has_element?(view, "#plan-tree #sound-box-plan #sound-plan")
      view |> form("#plan-form", sounds: %{"plan" => "bell"}) |> render_change()
      view |> form("#plan-form") |> render_submit()

      assert plan_saved(plan).sounds == %{"plan" => "bell"}
    end

    test "ouvir: escolhido, ou o padrão da posição na árvore", %{conn: conn, user: user} do
      plan = plan_for(user, %{sounds: %{"plan" => "bell"}})
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view |> element("#sound-play-plan") |> render_click()
      assert_push_event(view, "play_sound", %{id: "bell"})

      # Série é o bloco de nível 1; Tabata, o de nível 2.
      view |> element("#sound-play-serie") |> render_click()
      assert_push_event(view, "play_sound", %{id: "uplifting-flute"})

      view |> element("#sound-play-tabata") |> render_click()
      assert_push_event(view, "play_sound", %{id: "clear-announce-tones"})

      view |> element("#select-foco") |> render_click()
      view |> element("#sound-play-foco") |> render_click()
      assert_push_event(view, "play_sound", %{id: "software-interface-start"})

      render_hook(view, "preview_sound", %{"id" => "inexistente"})
      refute_push_event(view, "play_sound", _payload)
    end

    test "mobile: o som fica na tela cheia do item, sem seletor duplicado na árvore", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      render_hook(view, "viewport", %{"mobile" => true})

      refute has_element?(view, "#plan-mobile #sound-serie")

      view |> element("#open-foco") |> render_click()
      assert has_element?(view, "#item-editor #sound-foco")
      assert has_element?(view, "#item-editor #sound-play-foco")
    end
  end

  describe "duplicar" do
    test "bloco tem Duplicar no menu e a cópia leva os filhos", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      assert has_element?(view, "#duplicate-serie", "Duplicar")
      assert has_element?(view, "#duplicate-tabata", "Duplicar")

      view |> element("#duplicate-serie") |> render_click()

      assert has_element?(view, "#plan-total", "12:00")
    end
  end

  describe "edição no mobile (árvore compacta e edição em tela cheia)" do
    setup %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      render_hook(view, "viewport", %{"mobile" => true})
      %{view: view}
    end

    test "mostra o plano inteiro numa tela, sem a árvore de desktop", %{view: view} do
      refute has_element?(view, "#plan-tree")
      assert has_element?(view, "#plan-mobile #node-serie")
      assert has_element?(view, "#plan-mobile #node-tabata")
      assert has_element?(view, "#plan-mobile #node-foco")
      assert has_element?(view, "#add-timer-root")
      assert has_element?(view, "#add-block-root")
      refute has_element?(view, "#item-editor")
    end

    test "chevron recolhe o conteúdo do bloco", %{view: view} do
      view |> element("#toggle-serie") |> render_click()
      refute has_element?(view, "#node-tabata")
      assert has_element?(view, "#node-serie")
    end

    test "tocar num cronômetro abre a edição em tela cheia e Pronto fecha", %{view: view} do
      view |> element("#open-descanso") |> render_click()

      assert has_element?(view, "#item-editor")
      assert has_element?(view, "#mode-descanso")

      view
      |> form("#plan-form", nodes: %{"descanso" => %{"duration" => "1:00"}})
      |> render_change()

      assert has_element?(view, "#plan-total", "6:00")

      view |> element("#editor-done") |> render_click()
      refute has_element?(view, "#item-editor")
    end

    test "tocar num bloco edita a repetição", %{view: view} do
      view |> element("#open-serie") |> render_click()

      assert has_element?(view, "#item-editor #repeat-serie", "5")
      view |> element("#repeat-inc-serie") |> render_click()
      assert has_element?(view, "#repeat-serie", "6")
      assert has_element?(view, "#plan-total", "8:00")
    end

    test "deslizar revela Duplicar e Remover", %{view: view} do
      view |> element("#swipe-duplicate-serie") |> render_click()
      assert has_element?(view, "#node-serie")
      assert Enum.count(Regex.scan(~r/id="open-[^"]+"/, render(view))) > 6

      view |> element("#swipe-remove-descanso") |> render_click()
      refute has_element?(view, "#node-descanso")
    end

    test "remover o item aberto fecha a edição", %{view: view} do
      view |> element("#open-descanso") |> render_click()
      view |> element("#editor-remove-descanso") |> render_click()
      refute has_element?(view, "#item-editor")
    end

    test "voltar à largura de desktop traz a árvore de volta", %{view: view} do
      render_hook(view, "viewport", %{"mobile" => false})
      assert has_element?(view, "#plan-tree")
      refute has_element?(view, "#plan-mobile")
    end
  end

  describe "rascunho (recuperação após queda ou recarga)" do
    defp draft_for(key, tree, at \\ System.system_time(:millisecond) + 5_000) do
      %{"key" => key, "name" => "Rascunho", "description" => "", "tree" => tree, "at" => at}
    end

    test "cada alteração manda o rascunho para o navegador guardar", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      key = plan.id

      view |> element("#repeat-inc-tabata") |> render_click()

      assert_push_event(view, "draft_save", %{key: ^key, tree: tree})
      assert Enum.find(hd(tree)["children"], &(&1["id"] == "tabata"))["repeat"] == 2
    end

    test "o som do fim do plano vai no rascunho e volta ao restaurar", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view |> form("#plan-form", sounds: %{"plan" => "bell"}) |> render_change()
      assert_push_event(view, "draft_save", %{sounds: %{"plan" => "bell"}})

      # Recarga: a tela monta de novo e o navegador devolve o rascunho. Só o som
      # difere do salvo, e isso já basta para restaurar.
      {:ok, reloaded, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      tree = plan_saved(plan).tree

      draft =
        draft_for(plan.id, tree)
        |> Map.merge(%{"name" => "HIIT curto", "sounds" => %{"plan" => "bell"}})

      render_hook(reloaded, "restore_draft", draft)

      assert has_element?(reloaded, "#draft-banner")
      assert has_element?(reloaded, ~s(#sound-plan option[selected][value="bell"]))
    end

    test "rascunho sem a chave sounds (formato antigo) não apaga o som atual", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user, %{sounds: %{"plan" => "bell"}})
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      tree = [QuizProject.Plans.Tree.new_timer(%{"id" => "t1", "duration_ms" => 90_000})]

      render_hook(view, "restore_draft", draft_for(plan.id, tree))

      assert has_element?(view, "#draft-banner")
      assert has_element?(view, ~s(#sound-plan option[selected][value="bell"]))
    end

    test "som inválido no rascunho é descartado e descartar volta ao som salvo", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user, %{sounds: %{"plan" => "bell"}})
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      tree = plan_saved(plan).tree

      draft =
        plan.id
        |> draft_for(tree)
        |> Map.merge(%{
          "name" => "HIIT curto",
          "sounds" => %{"plan" => "inexistente", "timer" => "bell"}
        })

      render_hook(view, "restore_draft", draft)
      assert has_element?(view, "#draft-banner")
      refute has_element?(view, "#sound-plan option[selected][value=bell]")

      view |> element("#draft-discard") |> render_click()
      assert has_element?(view, ~s(#sound-plan option[selected][value="bell"]))
    end

    test "restaura o rascunho ao montar do zero e mostra o aviso", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans/new")

      tree = [
        QuizProject.Plans.Tree.new_timer(%{
          "id" => "t1",
          "name" => "Foco",
          "duration_ms" => 90_000
        })
      ]

      render_hook(view, "restore_draft", draft_for("new", tree))

      assert has_element?(view, "#draft-banner")
      assert has_element?(view, "#node-t1")
      assert has_element?(view, "#plan-total", "1:30")
      assert has_element?(view, "#plan-name[value=Rascunho]")
    end

    test "descartar volta ao estado salvo", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      tree = [QuizProject.Plans.Tree.new_timer(%{"id" => "t1", "duration_ms" => 90_000})]
      render_hook(view, "restore_draft", draft_for(plan.id, tree))
      assert has_element?(view, "#plan-total", "1:30")

      view |> element("#draft-discard") |> render_click()

      refute has_element?(view, "#draft-banner")
      assert has_element?(view, "#plan-total", "7:00")
      assert_push_event(view, "draft_clear", %{key: _})
    end

    test "ignora rascunho de outro plano, antigo ou mais velho que o salvamento", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      tree = [QuizProject.Plans.Tree.new_timer(%{"id" => "t1", "duration_ms" => 90_000})]

      render_hook(view, "restore_draft", draft_for("outro-id", tree))
      render_hook(view, "restore_draft", draft_for(plan.id, tree, 1_000))

      render_hook(
        view,
        "restore_draft",
        draft_for(plan.id, tree, System.system_time(:millisecond) - 1_000)
      )

      refute has_element?(view, "#draft-banner")
      assert has_element?(view, "#plan-total", "7:00")
    end

    test "rascunho inválido não entra", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans/new")

      bad = [
        %{"id" => "x", "kind" => "timer", "name" => "A", "color" => "pink", "duration_ms" => 1000}
      ]

      render_hook(view, "restore_draft", draft_for("new", bad))

      refute has_element?(view, "#draft-banner")
      assert has_element?(view, "#plan-tree-empty")
    end

    test "salvar avisa o navegador para limpar o rascunho", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      key = plan.id

      view |> form("#plan-form") |> render_submit()

      assert_push_event(view, "draft_clear", %{key: ^key})
    end
  end
end
