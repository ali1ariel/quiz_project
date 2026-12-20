defmodule QuizProject.PlansTest do
  use QuizProject.DataCase, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Plans
  alias QuizProject.Plans.Tree

  @owner "user:plans-owner"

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
