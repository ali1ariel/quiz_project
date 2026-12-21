defmodule QuizProjectWeb.PlansArchivedLiveTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuizProject.PlanFixtures

  alias QuizProject.Clocks
  alias QuizProject.Clocks.History
  alias QuizProject.Plans
  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.Run

  setup :register_and_log_in_user

  defp archived_plan(user, attrs \\ %{}) do
    {:ok, plan} =
      Plans.create_plan(
        "user:#{user.id}",
        Map.merge(%{name: "Antigo", tree: warmup_tree()}, attrs)
      )

    {:ok, plan} = Plans.archive_plan(plan)
    plan
  end

  describe "domínio" do
    test "plano arquivado não aceita edição, e volta a aceitar depois de desarquivado" do
      {:ok, plan} = Plans.create_plan("user:dono", %{name: "Plano", tree: warmup_tree()})
      {:ok, archived} = Plans.archive_plan(plan)

      assert Plans.archived?(archived)

      assert {:error, :archived} =
               Plans.update_plan(archived, %{name: "Novo", tree: warmup_tree()})

      assert {:error, :archived} = Plans.update_details(archived, %{name: "Novo"})

      {:ok, restored} = Plans.unarchive_plan(archived)
      refute Plans.archived?(restored)
      assert {:ok, %{name: "Novo"}} = Plans.update_details(restored, %{name: "Novo"})
    end
  end

  describe "página de leitura" do
    test "abre, mas sem editar nem executar, com o aviso", %{conn: conn, user: user} do
      plan = archived_plan(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}")

      assert has_element?(view, "#plan-archived-note")
      assert has_element?(view, "#plan-tree")
      refute has_element?(view, "#plan-run")
      refute has_element?(view, "#plan-edit")
    end

    test "plano ativo continua com editar e executar, sem aviso", %{conn: conn, user: user} do
      {:ok, plan} = Plans.create_plan("user:#{user.id}", %{name: "Ativo", tree: warmup_tree()})
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}")

      assert has_element?(view, "#plan-run")
      assert has_element?(view, "#plan-edit")
      refute has_element?(view, "#plan-archived-note")
    end

    test "template arquivado não edita nome e descrição", %{conn: conn, user: user} do
      template = archived_plan(user, %{name: "Modelo", template: true})
      {:ok, view, _html} = live(conn, ~p"/plans/#{template.id}")

      refute has_element?(view, "#plan-details-edit")

      render_hook(view, "edit_details", %{})
      refute has_element?(view, "#plan-details-save")

      render_hook(view, "save_details", %{"plan" => %{"name" => "Outro", "description" => ""}})
      assert {:ok, %{name: "Modelo"}} = Plans.get_plan(template.id)
    end
  end

  describe "telas bloqueadas, também por URL direta" do
    test "editar", %{conn: conn, user: user} do
      plan = archived_plan(user)
      to = "/plans/#{plan.id}"

      assert {:error, {:live_redirect, %{to: ^to, flash: %{"error" => message}}}} =
               live(conn, ~p"/plans/#{plan.id}/edit")

      assert message =~ "não pode ser editado"
    end

    test "executar", %{conn: conn, user: user} do
      plan = archived_plan(user)
      to = "/plans/#{plan.id}"

      assert {:error, {:live_redirect, %{to: ^to, flash: %{"error" => message}}}} =
               live(conn, ~p"/plans/#{plan.id}/run")

      assert message =~ "não pode ser executado"
    end

    test "histórico de execução e o detalhe de uma execução", %{conn: conn, user: user} do
      {:ok, plan} =
        Plans.create_plan("user:#{user.id}", %{name: "Com histórico", tree: warmup_tree()})

      {:ok, snapshot} = Run.start_over(plan, Flatten.run(plan.tree).total_ms)
      {:ok, _} = Clocks.play(snapshot.id)
      {:ok, _} = Clocks.reset(snapshot.id)
      session = History.last_session(snapshot.id)
      {:ok, _} = Plans.archive_plan(plan)

      to = "/plans/#{plan.id}"

      assert {:error, {:live_redirect, %{to: ^to}}} = live(conn, ~p"/plans/#{plan.id}/history")

      assert {:error, {:live_redirect, %{to: ^to}}} =
               live(conn, ~p"/plans/#{plan.id}/history/#{session.id}")

      # O dado continua guardado: volta a abrir quando o plano é desarquivado.
      {:ok, archived} = Plans.get_plan(plan.id)
      {:ok, _} = Plans.unarchive_plan(archived)
      assert {:ok, _view, _html} = live(conn, ~p"/plans/#{plan.id}/history/#{session.id}")
    end

    test "novo plano a partir de um template arquivado", %{conn: conn, user: user} do
      template = archived_plan(user, %{name: "Modelo", template: true})

      assert {:error, {:live_redirect, %{to: "/plans"}}} =
               live(conn, ~p"/plans/new?from=#{template.id}")
    end
  end
end
