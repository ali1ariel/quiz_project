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

  describe "navegação principal" do
    test "o header leva a Cronômetros e marca o item como ativo", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans")

      assert has_element?(view, ~s(#desktop-nav-plans[href="/plans"]))
      assert has_element?(view, ~s(#mobile-nav-plans[href="/plans"]))
      assert has_element?(view, ~s(#desktop-nav-plans[aria-current="page"]))
    end
  end

  describe "lista" do
    test "estado vazio e link para criar", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans")

      assert has_element?(view, "#items-empty")
      assert has_element?(view, "#plan-new")
    end

    test "mostra o plano com total e miniatura", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans")

      assert has_element?(view, "#items-#{plan.id}", "HIIT curto")
      assert has_element?(view, "#items-#{plan.id}", "7:00")
      assert has_element?(view, "#items-#{plan.id}", "Série")
      assert has_element?(view, "#items-#{plan.id}-link[href='/plans/#{plan.id}']")
    end

    test "círculos sob o card: abrir, editar, executar no meio, histórico e arquivar", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans")

      actions = "#items-#{plan.id}-actions"
      id = plan.id

      assert has_element?(
               view,
               "#{actions} > a:nth-child(1)#items-#{id}-open[href='/plans/#{id}']"
             )

      assert has_element?(
               view,
               "#{actions} > a:nth-child(2)#items-#{id}-edit[href='/plans/#{id}/edit']"
             )

      assert has_element?(
               view,
               "#{actions} > a:nth-child(3)#items-#{id}-run[href='/plans/#{id}/run']"
             )

      assert has_element?(
               view,
               "#{actions} > a:nth-child(4)#items-#{id}-history[href='/plans/#{id}/history']"
             )

      assert has_element?(view, "#{actions} > button:nth-child(5)#items-#{id}-archive")
      refute has_element?(view, "#items-#{id}-menu")
    end

    test "template aparece só na aba Templates, sem executar nem editar", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      template = plan_for(user, %{name: "Modelo", template: true})

      {:ok, view, _html} = live(conn, ~p"/plans")
      assert has_element?(view, "#items-#{plan.id}")
      refute has_element?(view, "#items-#{template.id}")
      assert has_element?(view, "#tab-plans", "1")
      assert has_element?(view, "#tab-templates", "1")

      view |> element("#tab-templates") |> render_click()

      assert_patch(view, ~p"/plans?tab=templates")
      assert has_element?(view, "#items-#{template.id}", "Template")
      refute has_element?(view, "#items-#{plan.id}")
      assert has_element?(view, "#items-#{template.id}-open")
      assert has_element?(view, "#items-#{template.id}-archive")
      refute has_element?(view, "#items-#{template.id}-run")
      refute has_element?(view, "#items-#{template.id}-history")
      refute has_element?(view, "#items-#{template.id}-edit")
    end

    test "arquivar pede confirmação com o nome, tira o card e a contagem, e não apaga o plano", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      keep = plan_for(user, %{name: "Outro plano"})
      {:ok, view, _html} = live(conn, ~p"/plans")

      assert has_element?(view, "#items-#{plan.id}-archive[data-confirm*='HIIT curto']")
      assert has_element?(view, "#tab-plans", "2")

      view |> element("#items-#{plan.id}-archive") |> render_click()

      refute has_element?(view, "#items-#{plan.id}")
      assert has_element?(view, "#items-#{keep.id}")
      assert has_element?(view, "#tab-plans", "1")
      assert render(view) =~ "foi arquivado"

      assert {:ok, %{archived_at: %DateTime{}}} = Plans.get_plan(plan.id)
      assert Enum.map(Plans.list_plans("user:#{user.id}"), & &1.id) == [keep.id]
    end

    test "arquivar um template tira o card da aba e a contagem", %{conn: conn, user: user} do
      template = plan_for(user, %{name: "Modelo", template: true})
      {:ok, view, _html} = live(conn, ~p"/plans?tab=templates")

      assert has_element?(view, "#items-#{template.id}")
      view |> element("#items-#{template.id}-archive") |> render_click()

      refute has_element?(view, "#items-#{template.id}")
      assert has_element?(view, "#tab-templates", "0")
    end

    test "plano arquivado em outro aparelho some desta tela", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans")
      assert has_element?(view, "#items-#{plan.id}")

      {:ok, _} = Plans.archive_plan(plan)

      refute has_element?(view, "#items-#{plan.id}")
      assert has_element?(view, "#tab-plans", "0")
    end

    test "desarquivar traz o plano de volta, também ao vivo", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, archived} = Plans.archive_plan(plan)
      {:ok, view, _html} = live(conn, ~p"/plans")
      refute has_element?(view, "#items-#{plan.id}")

      {:ok, _} = Plans.unarchive_plan(archived)

      assert has_element?(view, "#items-#{plan.id}")
      assert has_element?(view, "#tab-plans", "1")
    end

    test "não arquiva plano de outra pessoa", %{conn: conn} do
      {:ok, theirs} = Plans.create_plan("user:alheio", %{name: "Alheio", tree: hiit_tree()})
      {:ok, view, _html} = live(conn, ~p"/plans")

      render_hook(view, "archive", %{"id" => theirs.id})

      assert render(view) =~ "Não foi possível arquivar"
      assert {:ok, %{archived_at: nil}} = Plans.get_plan(theirs.id)
    end

    test "Arquivados é a quarta aba, encostada à direita da barra", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans")

      assert has_element?(view, "#plans-tabs > a:nth-child(4)#tab-archived.ml-auto")
      assert has_element?(view, "#tab-archived[href='/plans?tab=archived']")
      assert has_element?(view, "#tab-plans[aria-current=page]")
      refute has_element?(view, "#tab-archived[aria-current=page]")

      view |> element("#tab-archived") |> render_click()
      assert_patch(view, ~p"/plans?tab=archived")
      assert has_element?(view, "#tab-archived[aria-current=page]")

      {:ok, view, _html} = live(conn, ~p"/plans?tab=clocks")
      assert has_element?(view, "#tab-archived")
    end

    test "tela de arquivados: só abrir e desarquivar, sem novo plano", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      template = plan_for(user, %{name: "Modelo", template: true})
      visible = plan_for(user, %{name: "Visível"})
      {:ok, _} = Plans.archive_plan(plan)
      {:ok, _} = Plans.archive_plan(template)

      {:ok, view, _html} = live(conn, ~p"/plans")
      view |> element("#tab-archived") |> render_click()
      assert_patch(view, ~p"/plans?tab=archived")

      assert has_element?(view, "#archived-note")
      assert has_element?(view, "#items-#{plan.id}-open")
      assert has_element?(view, "#items-#{plan.id}-unarchive")
      assert has_element?(view, "#items-#{template.id}-unarchive")
      refute has_element?(view, "#items-#{plan.id}-archive")
      refute has_element?(view, "#items-#{plan.id}-run")
      refute has_element?(view, "#items-#{visible.id}")
      refute has_element?(view, "#plan-new")

      view |> element("#tab-plans") |> render_click()
      assert_patch(view, ~p"/plans")
      assert has_element?(view, "#items-#{visible.id}")
      refute has_element?(view, "#items-#{plan.id}")
    end

    test "desarquivar tira da tela de arquivados e devolve o plano à lista", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, _} = Plans.archive_plan(plan)
      {:ok, view, _html} = live(conn, ~p"/plans?tab=archived")

      view |> element("#items-#{plan.id}-unarchive") |> render_click()

      refute has_element?(view, "#items-#{plan.id}")
      assert has_element?(view, "#items-empty")
      assert render(view) =~ "voltou para a lista"
      assert [%{id: id}] = Plans.list_plans("user:#{user.id}")
      assert id == plan.id
    end

    test "tela de arquivados acompanha os outros aparelhos", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans?tab=archived")
      assert has_element?(view, "#items-empty")

      {:ok, archived} = Plans.archive_plan(plan)
      assert has_element?(view, "#items-#{plan.id}-unarchive")

      {:ok, _} = Plans.unarchive_plan(archived)
      refute has_element?(view, "#items-#{plan.id}")
    end

    test "não desarquiva plano de outra pessoa", %{conn: conn} do
      {:ok, theirs} = Plans.create_plan("user:alheio", %{name: "Alheio", tree: hiit_tree()})
      {:ok, theirs} = Plans.archive_plan(theirs)
      {:ok, view, _html} = live(conn, ~p"/plans?tab=archived")

      render_hook(view, "unarchive", %{"id" => theirs.id})

      assert render(view) =~ "Não foi possível desarquivar"
      assert {:ok, %{archived_at: %DateTime{}}} = Plans.get_plan(theirs.id)
    end

    test "plano criado em outro aparelho aparece na lista e nas contagens", %{
      conn: conn,
      user: user
    } do
      {:ok, view, _html} = live(conn, ~p"/plans")
      assert has_element?(view, "#items-empty")
      assert has_element?(view, "#tab-plans", "0")

      plan = plan_for(user)

      assert has_element?(view, "#items-#{plan.id}", "HIIT curto")
      assert has_element?(view, "#tab-plans", "1")
    end

    test "template criado em outro aparelho só muda a contagem da aba", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/plans")

      template = plan_for(user, %{name: "Modelo", template: true})

      refute has_element?(view, "#items-#{template.id}")
      assert has_element?(view, "#tab-templates", "1")
      assert has_element?(view, "#tab-plans", "0")
    end

    test "plano editado em outro aparelho atualiza o card", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans")

      {:ok, _} = Plans.update_plan(plan, %{name: "HIIT longo", tree: hiit_tree()})

      assert has_element?(view, "#items-#{plan.id}", "HIIT longo")
      assert has_element?(view, "#tab-plans", "1")
    end

    test "o que outra conta cria não aparece", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans")

      {:ok, _} =
        Plans.create_plan("user:#{Ecto.UUID.generate()}", %{
          name: "Alheio",
          tree: hiit_tree()
        })

      refute has_element?(view, "#items", "Alheio")
      assert has_element?(view, "#tab-plans", "0")
    end

    test "aba desconhecida cai em planos", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans?tab=qualquer")

      assert has_element?(view, "#tab-plans[aria-current=page]")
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

  describe "template" do
    defp template_for(user, attrs \\ %{}),
      do: plan_for(user, Map.merge(%{name: "Modelo", template: true}, attrs))

    test "na tela de novo plano há Salvar como template; ao editar, não", %{
      conn: conn,
      user: user
    } do
      {:ok, view, _html} = live(conn, ~p"/plans/new")
      assert has_element?(view, "#plan-save-template")
      assert has_element?(view, "#plan-save")

      plan = plan_for(user)
      {:ok, edit_view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      refute has_element?(edit_view, "#plan-save-template")
    end

    test "salvar como template cria o plano como template e abre sem Editar nem Executar", %{
      conn: conn,
      user: user
    } do
      {:ok, view, _html} = live(conn, ~p"/plans/new")
      view |> element("#add-timer-root") |> render_click()
      view |> form("#plan-form", plan: %{name: "Meu modelo"}) |> render_change()

      assert {:ok, show, _html} =
               view |> element("#plan-save-template") |> render_click() |> follow_redirect(conn)

      assert has_element?(show, "#plan-title", "Meu modelo")
      assert has_element?(show, "#plan-template-badge")
      refute has_element?(show, "#plan-edit")
      refute has_element?(show, "#plan-run")

      assert [%{name: "Meu modelo", template: true}] = Plans.list_plans("user:#{user.id}")
    end

    test "salvar como template sem nome dá erro e não cria nada", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/plans/new")
      view |> element("#add-timer-root") |> render_click()
      view |> element("#plan-save-template") |> render_click()

      assert has_element?(view, "#flash-error")
      assert Plans.list_plans("user:#{user.id}") == []
    end

    test "a tela de edição de um template redireciona para a visualização", %{
      conn: conn,
      user: user
    } do
      plan = template_for(user)

      assert {:error, {:live_redirect, %{to: to, flash: flash}}} =
               live(conn, ~p"/plans/#{plan.id}/edit")

      assert to == "/plans/#{plan.id}"
      assert flash["error"] =~ "template"
    end

    test "o evento de salvar como template numa edição é ignorado", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      render_hook(view, "save_template", %{})

      assert [only] = Plans.list_plans("user:#{user.id}")
      assert only.id == plan.id and only.template == false
    end

    test "a lista marca o template", %{conn: conn, user: user} do
      template_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans?tab=templates")

      assert has_element?(view, "#items", "Template")
    end
  end

  describe "novo plano a partir de um template (?from=)" do
    defp from_path(template), do: ~p"/plans/new?from=#{template.id}"

    defp template_with(user, attrs \\ %{}),
      do: plan_for(user, Map.merge(%{name: "Modelo", template: true}, attrs))

    test "abre a tela de plano novo preenchida com a cópia, com o nome \"- Copia 1\"", %{
      conn: conn,
      user: user
    } do
      template =
        template_with(user, %{description: "Descrição do modelo", sounds: %{"plan" => "bell"}})

      {:ok, view, _html} = live(conn, from_path(template))

      assert has_element?(view, "#plan-name[value='Modelo - Copia 1']")
      assert has_element?(view, "#plan-description[value='Descrição do modelo']")
      assert has_element?(view, "#node-serie")
      assert has_element?(view, ~s(#sound-plan option[selected][value="bell"]))
      # É tela de plano novo: oferece as duas gravações e nunca a de plano editado.
      assert has_element?(view, "#plan-save")
      assert has_element?(view, "#plan-save-template")
      refute has_element?(view, "#plan-save-copy")
    end

    test "tem rascunho próprio: a chave não é a do plano em branco", %{conn: conn, user: user} do
      template = template_with(user)

      {:ok, from_view, _html} = live(conn, from_path(template))
      assert has_element?(from_view, "#plan-edit[data-draft-key='new-from-#{template.id}']")

      {:ok, blank_view, _html} = live(conn, ~p"/plans/new")
      assert has_element?(blank_view, "#plan-edit[data-draft-key='new']")
    end

    test "rascunho do plano em branco (chave new) não sobrescreve a cópia do template", %{
      conn: conn,
      user: user
    } do
      template = template_with(user)
      {:ok, view, _html} = live(conn, from_path(template))

      stale = [QuizProject.Plans.Tree.new_timer(%{"id" => "velho", "duration_ms" => 90_000})]

      render_hook(view, "restore_draft", %{
        "key" => "new",
        "name" => "Rascunho em branco",
        "description" => "",
        "tree" => stale,
        "at" => System.system_time(:millisecond) + 5_000
      })

      refute has_element?(view, "#draft-banner")
      refute has_element?(view, "#node-velho")
      assert has_element?(view, "#plan-name[value='Modelo - Copia 1']")

      # O rascunho com a chave certa volta normalmente.
      render_hook(view, "restore_draft", %{
        "key" => "new-from-#{template.id}",
        "name" => "Modelo - Copia 1",
        "description" => "",
        "tree" => stale,
        "at" => System.system_time(:millisecond) + 5_000
      })

      assert has_element?(view, "#draft-banner")
      assert has_element?(view, "#node-velho")
    end

    test "Salvar plano cria um plano comum e o template fica intacto", %{conn: conn, user: user} do
      template = template_with(user)
      {:ok, view, _html} = live(conn, from_path(template))

      view |> element("#repeat-inc-serie") |> render_click()
      {:ok, show, _html} = view |> form("#plan-form") |> render_submit() |> follow_redirect(conn)

      refute has_element?(show, "#plan-template-badge")
      assert has_element?(show, "#plan-title", "Modelo - Copia 1")

      novo = Enum.find(Plans.list_plans("user:#{user.id}"), &(&1.id != template.id))
      assert novo.template == false
      assert QuizProject.Plans.Tree.find(novo.tree, "serie")["repeat"] == 6

      original = plan_saved(template)
      assert original.template and original.name == "Modelo"
      assert QuizProject.Plans.Tree.find(original.tree, "serie")["repeat"] == 5
    end

    test "editar um template: partir dele, modificar e salvar como template", %{
      conn: conn,
      user: user
    } do
      template = template_with(user, %{sounds: %{"plan" => "bell"}})
      {:ok, view, _html} = live(conn, from_path(template))

      view |> element("#repeat-inc-serie") |> render_click()

      {:ok, show, _html} =
        view |> element("#plan-save-template") |> render_click() |> follow_redirect(conn)

      assert has_element?(show, "#plan-template-badge")
      refute has_element?(show, "#plan-edit")

      novo = Enum.find(Plans.list_plans("user:#{user.id}"), &(&1.id != template.id))
      assert novo.template and novo.name == "Modelo - Copia 1"
      assert novo.sounds == %{"plan" => "bell"}
      assert QuizProject.Plans.Tree.find(novo.tree, "serie")["repeat"] == 6
      assert plan_saved(template).name == "Modelo"
    end

    test "o nome da cópia só ganha - Copia x em caso de conflito", %{
      conn: conn,
      user: user
    } do
      template = template_with(user)

      {:ok, view, _html} = live(conn, from_path(template))
      view |> form("#plan-form", plan: %{name: "Outro nome"}) |> render_change()
      view |> form("#plan-form") |> render_submit()

      # Segunda cópia do mesmo template: o x é o menor número livre.
      {:ok, view2, _html} = live(conn, from_path(template))
      assert has_element?(view2, "#plan-name[value='Modelo - Copia 1']")
      view2 |> form("#plan-form") |> render_submit()

      {:ok, view3, _html} = live(conn, from_path(template))
      assert has_element?(view3, "#plan-name[value='Modelo - Copia 2']")

      names = "user:#{user.id}" |> Plans.list_plans() |> Enum.map(& &1.name) |> Enum.sort()
      assert names == ["Modelo", "Modelo - Copia 1", "Outro nome"]
    end

    test "só abre a partir de template do próprio usuário", %{conn: conn, user: user} do
      comum = plan_for(user)

      assert {:error, {:live_redirect, %{to: "/plans", flash: flash}}} =
               live(conn, from_path(comum))

      assert flash["error"] =~ "Template"

      {:ok, alheio} =
        Plans.create_plan("user:outro", %{
          name: "Alheio",
          tree: hiit_tree(),
          template: true
        })

      assert {:error, {:live_redirect, %{to: "/plans"}}} = live(conn, from_path(alheio))

      assert {:error, {:live_redirect, %{to: "/plans"}}} =
               live(conn, ~p"/plans/new?from=nao-existe")
    end
  end

  describe "nome e descrição do template" do
    test "são editáveis na visualização, e o resto continua intacto", %{conn: conn, user: user} do
      template = template_with(user, %{sounds: %{"plan" => "bell"}})
      {:ok, view, _html} = live(conn, ~p"/plans/#{template.id}")

      refute has_element?(view, "#plan-details-form")
      view |> element("#plan-details-edit") |> render_click()
      assert has_element?(view, "#plan-details-form")

      view
      |> form("#plan-details-form", plan: %{name: "Modelo novo", description: "Nova descrição"})
      |> render_submit()

      assert has_element?(view, "#plan-title", "Modelo novo")
      assert has_element?(view, "#plan-description", "Nova descrição")
      refute has_element?(view, "#plan-details-form")
      assert has_element?(view, "#plan-template-badge")

      saved = plan_saved(template)
      assert {saved.name, saved.description} == {"Modelo novo", "Nova descrição"}
      assert saved.template
      assert saved.sounds == %{"plan" => "bell"}
      assert QuizProject.Plans.Tree.duration_ms(saved.tree) == 420_000
    end

    test "cancelar descarta, e nome em branco dá erro sem salvar", %{conn: conn, user: user} do
      template = template_with(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{template.id}")

      view |> element("#plan-details-edit") |> render_click()
      view |> element("#plan-details-cancel") |> render_click()
      refute has_element?(view, "#plan-details-form")

      view |> element("#plan-details-edit") |> render_click()
      view |> form("#plan-details-form", plan: %{name: "   "}) |> render_submit()

      assert has_element?(view, "#flash-error")
      assert has_element?(view, "#plan-details-form")
      assert plan_saved(template).name == "Modelo"
    end

    test "plano comum não tem esse editor, e o evento forjado é ignorado", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}")

      refute has_element?(view, "#plan-details-edit")
      render_hook(view, "edit_details", %{})
      render_hook(view, "save_details", %{"plan" => %{"name" => "Burlado"}})

      refute has_element?(view, "#plan-details-form")
      assert plan_saved(plan).name == "HIIT curto"
    end
  end

  describe "salvar plano e criar plano editado" do
    test "Salvar plano atualiza o plano aberto e não cria outro", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view |> form("#plan-form", plan: %{name: "Renomeado"}) |> render_change()

      assert has_element?(view, "#plan-save[type=submit]")
      {:ok, _show, _html} = view |> form("#plan-form") |> render_submit() |> follow_redirect(conn)

      assert Plans.get_plan(plan.id) |> elem(1) |> Map.fetch!(:name) == "Renomeado"
      assert [only] = Plans.list_plans("user:#{user.id}")
      assert only.id == plan.id
    end

    test "Criar plano editado cria um novo e deixa o antigo como estava", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user, %{sounds: %{"plan" => "bell"}})
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view |> element("#repeat-inc-serie") |> render_click()
      view |> form("#plan-form", plan: %{name: "HIIT longo"}) |> render_change()
      view |> form("#plan-form", sounds: %{"plan" => "happy-bells"}) |> render_change()

      assert {:ok, show, _html} =
               view |> element("#plan-save-copy") |> render_click() |> follow_redirect(conn)

      assert has_element?(show, "#plan-title", "HIIT longo")
      assert_push_event(view, "draft_clear", %{key: _})

      original = Plans.get_plan(plan.id) |> elem(1)
      assert original.name == "HIIT curto"
      assert QuizProject.Plans.Tree.find(original.tree, "serie")["repeat"] == 5
      assert original.sounds == %{"plan" => "bell"}

      assert [copy] = Enum.reject(Plans.list_plans("user:#{user.id}"), &(&1.id == plan.id))
      assert copy.name == "HIIT longo"
      assert QuizProject.Plans.Tree.find(copy.tree, "serie")["repeat"] == 6
      assert copy.sounds == %{"plan" => "happy-bells"}
    end

    test "Criar plano editado sem trocar o nome conflita com o original e ganha - Copia 1", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view |> element("#repeat-inc-serie") |> render_click()
      view |> element("#plan-save-copy") |> render_click()

      assert ["HIIT curto", "HIIT curto - Copia 1"] ==
               "user:#{user.id}" |> Plans.list_plans() |> Enum.map(& &1.name) |> Enum.sort()
    end

    test "Criar plano editado com erro não cria nada", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view |> form("#plan-form", plan: %{name: ""}) |> render_change()
      view |> element("#plan-save-copy") |> render_click()

      assert has_element?(view, "#flash-error")
      assert [_only] = Plans.list_plans("user:#{user.id}")
    end

    test "no plano novo só existe Salvar plano", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans/new")

      assert has_element?(view, "#plan-save")
      refute has_element?(view, "#plan-save-copy")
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

    test "sem som: grava none, desativa o Ouvir e não toca nada", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view |> element("#select-foco") |> render_click()
      refute has_element?(view, "#sound-play-foco[disabled]")
      assert has_element?(view, ~s(#sound-foco option[value="none"]), "Sem som")

      view |> form("#plan-form", nodes: %{"foco" => %{"sound" => "none"}}) |> render_change()
      assert has_element?(view, "#sound-play-foco[disabled]")

      # Evento forjado, já que o botão está desativado.
      render_hook(view, "preview_sound", %{"id" => "foco"})
      refute_push_event(view, "play_sound", _payload)

      view |> form("#plan-form") |> render_submit()
      assert QuizProject.Plans.Tree.find(plan_saved(plan).tree, "foco")["sound"] == "none"

      # Voltar a Padrão reativa o Ouvir.
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      view |> element("#select-foco") |> render_click()
      assert has_element?(view, "#sound-play-foco[disabled]")
      view |> form("#plan-form", nodes: %{"foco" => %{"sound" => ""}}) |> render_change()
      refute has_element?(view, "#sound-play-foco[disabled]")
    end

    test "sem som também vale para bloco e para o fim do plano", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      view
      |> form("#plan-form",
        nodes: %{"serie" => %{"sound" => "none"}},
        sounds: %{"plan" => "none"}
      )
      |> render_change()

      assert has_element?(view, "#sound-play-serie[disabled]")
      assert has_element?(view, "#sound-play-plan[disabled]")
      refute has_element?(view, "#sound-play-tabata[disabled]")

      view |> form("#plan-form") |> render_submit()

      saved = plan_saved(plan)
      assert QuizProject.Plans.Tree.find(saved.tree, "serie")["sound"] == "none"
      assert saved.sounds == %{"plan" => "none"}
    end

    test "contagem: o botão do cronômetro liga e desliga o mudo, e só ele (bloco não tem)", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      refute has_element?(view, "#countdown-serie")

      view |> element("#select-foco") |> render_click()
      assert has_element?(view, ~s(#sound-box-foco #countdown-foco[aria-pressed="false"]))

      # Ativa: só o quadrado com "123"; desativada: ganha o aro e a barra de proibido.
      assert has_element?(view, "#countdown-foco svg rect")
      refute has_element?(view, "#countdown-foco svg circle")

      view |> element("#countdown-foco") |> render_click()
      assert has_element?(view, ~s(#countdown-foco[aria-pressed="true"]))
      assert has_element?(view, "#countdown-foco svg circle")
      # O alerta de fim segue valendo: o Ouvir do cronômetro continua ativo.
      refute has_element?(view, "#sound-play-foco[disabled]")

      view |> form("#plan-form") |> render_submit()
      tree = plan_saved(plan).tree
      assert QuizProject.Plans.Tree.find(tree, "foco")["mute_countdown"] == true
      refute Map.has_key?(QuizProject.Plans.Tree.find(tree, "pausa"), "mute_countdown")

      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      view |> element("#select-foco") |> render_click()
      assert has_element?(view, ~s(#countdown-foco[aria-pressed="true"]))
      view |> element("#countdown-foco") |> render_click()
      assert has_element?(view, ~s(#countdown-foco[aria-pressed="false"]))
    end

    test "mobile: o mudo da contagem fica na tela cheia do cronômetro, não do bloco", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      render_hook(view, "viewport", %{"mobile" => true})

      view |> element("#open-serie") |> render_click()
      refute has_element?(view, "#item-editor #countdown-serie")

      view |> element("#editor-back") |> render_click()
      view |> element("#open-foco") |> render_click()
      assert has_element?(view, "#item-editor #countdown-foco")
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

  describe "pausa ao terminar" do
    defp saved_tree(plan), do: elem(Plans.get_plan(plan.id), 1).tree

    test "marca o cronômetro selecionado e grava no nó; bloco não tem o botão", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      refute has_element?(view, "#pause-at-end-serie")

      view |> element("#select-foco") |> render_click()
      assert has_element?(view, ~s(#pause-at-end-foco[aria-pressed="false"]))

      view |> element("#pause-at-end-foco") |> render_click()
      assert has_element?(view, ~s(#pause-at-end-foco[aria-pressed="true"]))

      view |> form("#plan-form") |> render_submit()

      tree = saved_tree(plan)
      assert QuizProject.Plans.Tree.find(tree, "foco")["pause_at_end"] == true
      refute Map.has_key?(QuizProject.Plans.Tree.find(tree, "pausa"), "pause_at_end")
    end

    test "clicar de novo desmarca", %{conn: conn, user: user} do
      tree = QuizProject.Plans.Tree.put_field(hiit_tree(), "foco", "pause_at_end", true)
      plan = plan_for(user, %{tree: tree})
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")

      # Na árvore recolhida, a linha do cronômetro já mostra a marca.
      assert has_element?(view, ~s(#node-foco [title="Pausa ao terminar"]))

      view |> element("#select-foco") |> render_click()
      assert has_element?(view, ~s(#pause-at-end-foco[aria-pressed="true"]))

      view |> element("#pause-at-end-foco") |> render_click()
      view |> form("#plan-form") |> render_submit()

      refute Map.has_key?(QuizProject.Plans.Tree.find(saved_tree(plan), "foco"), "pause_at_end")
    end

    test "mobile: o botão fica na tela cheia do cronômetro, não na do bloco", %{
      conn: conn,
      user: user
    } do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/edit")
      render_hook(view, "viewport", %{"mobile" => true})

      view |> element("#open-serie") |> render_click()
      refute has_element?(view, "#item-editor #pause-at-end-serie")

      view |> element("#editor-back") |> render_click()
      view |> element("#open-foco") |> render_click()
      assert has_element?(view, "#item-editor #pause-at-end-foco")

      view |> element("#pause-at-end-foco") |> render_click()
      view |> form("#plan-form") |> render_submit()

      assert QuizProject.Plans.Tree.find(saved_tree(plan), "foco")["pause_at_end"] == true
    end
  end

  describe "pausa ao terminar na execução" do
    test "a pílula liga e desliga a parada só nesta execução", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}/run")
      render_hook(view, "play", %{})

      assert has_element?(view, ~s(#run-pause-at-end[aria-pressed="false"]), "Segue direto")

      view |> element("#run-pause-at-end") |> render_click()
      assert has_element?(view, ~s(#run-pause-at-end[aria-pressed="true"]), "Pausa ao terminar")
      refute Map.has_key?(QuizProject.Plans.Tree.find(saved_tree(plan), "foco"), "pause_at_end")

      view |> element("#run-focus-open") |> render_click()
      assert has_element?(view, ~s(#focus-pause-at-end[aria-pressed="true"]))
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

  describe "aba Associações" do
    test "lista as rotinas e as atividades que usam o plano", %{conn: conn, user: user} do
      plan = plan_for(user)

      {:ok, rotina} = QuizProject.Routines.create_routine(user, %{name: "Dia de trabalho"})

      {:ok, _} =
        QuizProject.Routines.add_association(rotina, user, %{
          type: :plan,
          plan_id: plan.id,
          description: "criar os pomodoros"
        })

      {:ok, category} = QuizProject.Priorities.create_category(user, %{name: "Trabalho"})

      {:ok, item} =
        QuizProject.Priorities.create_item(user, category, %{item_type: :manual, title: "Rotina"})

      {:ok, atividade} =
        QuizProject.Priorities.create_activity(user, %{title: "Foco", item_id: item.id})

      {:ok, _} = QuizProject.Priorities.ActivityPlans.link(atividade, plan.id, user)

      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}")

      assert has_element?(view, "#plan-tab-associations")
      assert has_element?(view, "#plan-tree")
      refute has_element?(view, "#plan-associations")

      view |> element("#plan-tab-associations") |> render_click()

      assert has_element?(view, "#plan-routine-#{rotina.id}", "criar os pomodoros")
      assert has_element?(view, "#plan-activity-#{atividade.id}", "Trabalho › Rotina")
      refute has_element?(view, "#plan-tree")

      view |> element("#plan-tab-plan") |> render_click()
      assert has_element?(view, "#plan-tree")
    end

    test "sem nada ligado mostra os vazios", %{conn: conn, user: user} do
      plan = plan_for(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}")

      view |> element("#plan-tab-associations") |> render_click()

      assert has_element?(view, "#plan-routines-empty")
      assert has_element?(view, "#plan-activities-empty")
    end

    test "não mostra rotinas nem atividades de outro usuário", %{conn: conn, user: user} do
      plan = plan_for(user)

      {:ok, outro} =
        QuizProject.Accounts.register_user(
          %{email: "alheio@teste.com", password: "senha12345"},
          authorize?: false
        )

      {:ok, alheia} = QuizProject.Routines.create_routine(outro, %{name: "Alheia"})

      # Um plano só pode ser associado pelo próprio dono; aqui forçamos o vínculo
      # direto na tabela para provar que a consulta filtra por usuário.
      QuizProject.Routines.Association
      |> Ash.Changeset.for_create(
        :create,
        %{routine_id: alheia.id, type: :plan, plan_id: plan.id, description: "x"},
        authorize?: false
      )
      |> Ash.create!()

      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}")
      view |> element("#plan-tab-associations") |> render_click()

      assert has_element?(view, "#plan-routines-empty")
    end
  end
end
