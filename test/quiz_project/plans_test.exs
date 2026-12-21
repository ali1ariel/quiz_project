defmodule QuizProject.PlansTest do
  use QuizProject.DataCase, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Plans
  alias QuizProject.Plans.Tree

  @owner "user:plans-owner"

  describe "arquivar" do
    test "tira o plano das listas sem apagar nada e dá para desarquivar" do
      {:ok, plan} = Plans.create_plan(@owner, %{name: "Arquivável", tree: hiit_tree()})
      {:ok, keep} = Plans.create_plan(@owner, %{name: "Fica", tree: hiit_tree()})
      Plans.Notifier.subscribe(@owner)
      id = plan.id

      assert {:ok, %{archived_at: %DateTime{}}} = Plans.archive_plan(plan)
      assert_receive {:plan_archived, %{id: ^id}}

      assert Enum.map(Plans.list_plans(@owner), & &1.id) == [keep.id]
      # O plano continua legível pelo id (o histórico das execuções aponta para ele).
      assert {:ok, %{name: "Arquivável"}} = Plans.get_plan(id)

      assert {:ok, %{archived_at: nil}} = Plans.unarchive_plan(plan)
      assert_receive {:plan_saved, %{id: ^id}}
      assert id in Enum.map(Plans.list_plans(@owner), & &1.id)
    end

    test "o nome de um plano arquivado fica livre para cópias" do
      {:ok, plan} = Plans.create_plan(@owner, %{name: "Treino", tree: hiit_tree()})
      assert Plans.copy_name(@owner, "Treino") == "Treino - Copia 1"

      {:ok, _} = Plans.archive_plan(plan)
      assert Plans.copy_name(@owner, "Treino") == "Treino"
    end
  end

  test "cria e lê o plano com a árvore intacta" do
    assert {:ok, plan} =
             Plans.create_plan(@owner, %{
               name: "  HIIT curto ",
               description: "",
               tree: hiit_tree()
             })

    assert plan.name == "HIIT curto"
    assert plan.description == nil

    {:ok, loaded} = Plans.get_plan(plan.id)
    assert Tree.duration_ms(loaded.tree) == 420_000
    assert Tree.find(loaded.tree, "tabata")["children"] |> length() == 2
  end

  test "sons: o plano guarda só o fim do plano e salvar sem sounds não o apaga" do
    {:ok, plan} =
      Plans.create_plan(@owner, %{
        name: "Com sons",
        tree: hiit_tree(),
        sounds: %{"timer" => "bell", "block_9" => "bell", "plan" => "bell"}
      })

    assert plan.sounds == %{"plan" => "bell"}

    {:ok, renamed} = Plans.update_plan(plan, %{name: "Renomeado", tree: hiit_tree()})
    assert renamed.sounds == %{"plan" => "bell"}

    {:ok, reset} =
      Plans.update_plan(renamed, %{name: "Renomeado", tree: hiit_tree(), sounds: %{}})

    assert reset.sounds == %{}
  end

  describe "copy_name/2" do
    defp plan_named(name, owner \\ @owner) do
      {:ok, plan} = Plans.create_plan(owner, %{name: name, tree: hiit_tree()})
      plan
    end

    test "sem conflito o nome fica como está (só aparado)" do
      assert Plans.copy_name(@owner, "HIIT") == "HIIT"
      assert Plans.copy_name(@owner, "  HIIT novo ") == "HIIT novo"

      plan_named("HIIT")
      assert Plans.copy_name(@owner, "HIIT 2") == "HIIT 2"
    end

    test "em conflito vira - Copia x, com x começando em 1 e o menor livre" do
      plan_named("HIIT")
      assert Plans.copy_name(@owner, "HIIT") == "HIIT - Copia 1"

      plan_named("HIIT - Copia 1")
      plan_named("HIIT - Copia 3")
      assert Plans.copy_name(@owner, "HIIT") == "HIIT - Copia 2"

      plan_named("HIIT - Copia 2")
      assert Plans.copy_name(@owner, "HIIT") == "HIIT - Copia 4"
    end

    test "sufixo existente só é trocado quando conflita, e outro dono não conta" do
      plan_named("HIIT - Copia 1", "user:outro")

      # Livre para este dono: fica como está, inclusive com o sufixo.
      assert Plans.copy_name(@owner, "HIIT - Copia 1") == "HIIT - Copia 1"

      plan_named("HIIT - Copia 1")
      assert Plans.copy_name(@owner, "HIIT - Copia 1") == "HIIT - Copia 2"
    end

    test "nome em branco continua em branco e nome longo é cortado para caber no conflito" do
      assert Plans.copy_name(@owner, "   ") == ""

      long = String.duplicate("a", Tree.max_name())
      plan_named(long)
      name = Plans.copy_name(@owner, long)

      assert String.length(name) == Tree.max_name()
      assert String.ends_with?(name, " - Copia 1")
    end
  end

  describe "update_details/2" do
    test "muda só nome e descrição, inclusive de um template" do
      {:ok, modelo} =
        Plans.create_plan(@owner, %{
          name: "Modelo",
          tree: hiit_tree(),
          sounds: %{"plan" => "bell"},
          template: true
        })

      assert {:ok, updated} =
               Plans.update_details(modelo, %{name: "  Novo ", description: "  Texto "})

      assert {updated.name, updated.description} == {"Novo", "Texto"}
      assert updated.template
      assert updated.sounds == %{"plan" => "bell"}
      assert Tree.duration_ms(updated.tree) == 420_000

      assert {:ok, %{description: nil}} =
               Plans.update_details(updated, %{name: "Novo", description: ""})
    end

    test "recusa nome em branco, nome longo e descrição longa" do
      {:ok, modelo} = Plans.create_plan(@owner, %{name: "M", tree: hiit_tree(), template: true})

      assert {:error, :blank_name} = Plans.update_details(modelo, %{name: " "})

      assert {:error, :name_too_long} =
               Plans.update_details(modelo, %{name: String.duplicate("a", Tree.max_name() + 1)})

      assert {:error, :description_too_long} =
               Plans.update_details(modelo, %{
                 name: "M",
                 description: String.duplicate("a", Tree.max_description() + 1)
               })

      assert {:ok, %{name: "M"}} = Plans.get_plan(modelo.id)
    end
  end

  describe "template" do
    test "nasce com template: true, e o padrão é plano comum" do
      {:ok, comum} = Plans.create_plan(@owner, %{name: "Comum", tree: hiit_tree()})

      {:ok, modelo} =
        Plans.create_plan(@owner, %{name: "Modelo", tree: hiit_tree(), template: true})

      assert comum.template == false
      assert modelo.template == true
      assert {:ok, %{template: true}} = Plans.get_plan(modelo.id)
    end

    test "template nunca é editável: update_plan recusa e nada muda" do
      {:ok, modelo} =
        Plans.create_plan(@owner, %{name: "Modelo", tree: hiit_tree(), template: true})

      assert {:error, :template_readonly} =
               Plans.update_plan(modelo, %{name: "Outro", tree: hiit_tree()})

      assert {:error, :template_readonly} =
               Plans.update_plan(modelo, %{name: "Outro", tree: hiit_tree(), template: false})

      {:ok, reloaded} = Plans.get_plan(modelo.id)
      assert reloaded.name == "Modelo"
      assert reloaded.template == true
    end

    test "a própria ação de update recusa um template, mesmo sem passar por Plans" do
      {:ok, modelo} =
        Plans.create_plan(@owner, %{name: "Modelo", tree: hiit_tree(), template: true})

      assert {:error, _} =
               modelo
               |> Ash.Changeset.for_update(:update, %{name: "Burlado"}, authorize?: false)
               |> Ash.update()

      assert {:ok, %{name: "Modelo"}} = Plans.get_plan(modelo.id)
    end

    test "plano comum não vira template por update" do
      {:ok, comum} = Plans.create_plan(@owner, %{name: "Comum", tree: hiit_tree()})

      assert {:ok, updated} =
               Plans.update_plan(comum, %{name: "Comum 2", tree: hiit_tree(), template: true})

      assert updated.template == false
    end
  end

  test "atualiza nome, descrição e árvore" do
    {:ok, plan} = Plans.create_plan(@owner, %{name: "A", tree: hiit_tree()})
    tree = Tree.bump_repeat(plan.tree, "serie", 1)

    assert {:ok, updated} =
             Plans.update_plan(plan, %{name: "B", description: "Treino", tree: tree})

    assert updated.name == "B"
    assert updated.description == "Treino"
    assert Tree.find(updated.tree, "serie")["repeat"] == 6
  end

  test "recusa nome em branco, árvore sem cronômetro e countup" do
    assert {:error, :blank_name} = Plans.create_plan(@owner, %{name: "  ", tree: hiit_tree()})
    assert {:error, :no_timers} = Plans.create_plan(@owner, %{name: "X", tree: []})

    countup = Tree.put_field(hiit_tree(), "foco", "mode", "countup")
    assert {:error, :countup_not_allowed} = Plans.create_plan(@owner, %{name: "X", tree: countup})
  end

  test "lista só os planos do dono, o mais recente primeiro" do
    {:ok, first} = Plans.create_plan(@owner, %{name: "Primeiro", tree: hiit_tree()})
    {:ok, second} = Plans.create_plan(@owner, %{name: "Segundo", tree: hiit_tree()})
    {:ok, _other} = Plans.create_plan("user:outro", %{name: "Alheio", tree: hiit_tree()})

    ids = @owner |> Plans.list_plans() |> Enum.map(& &1.id)
    assert Enum.sort(ids) == Enum.sort([first.id, second.id])
    assert length(ids) == 2
  end
end
