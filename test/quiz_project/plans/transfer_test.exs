defmodule QuizProject.Plans.TransferTest do
  use QuizProject.DataCase, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Plans
  alias QuizProject.Plans.Transfer
  alias QuizProject.Plans.Tree

  @owner "user:dono"

  defp plan!(attrs \\ %{}) do
    {:ok, plan} =
      Plans.create_plan(@owner, Map.merge(%{name: "HIIT", tree: hiit_tree()}, attrs))

    plan
  end

  defp roundtrip(plan),
    do: plan |> Transfer.export_json() |> then(&Transfer.import_json("user:outro", &1))

  describe "exportação" do
    test "traz o formato, a versão e a árvore sem ids" do
      doc = Transfer.export(plan!(%{description: "Treino"}))

      assert %{"format" => "quiz_project.plan", "version" => 1, "name" => "HIIT"} = doc
      assert doc["description"] == "Treino"

      ids =
        Enum.flat_map(doc["tree"], fn node ->
          [node["id"] | Enum.map(node["children"] || [], & &1["id"])]
        end)

      assert Enum.all?(ids, &is_nil/1)
    end

    test "nome de arquivo sem acento nem símbolos" do
      assert Transfer.filename(plan!(%{name: "Série Ágil / 5x!"})) == "serie-agil-5x.json"
      assert Transfer.filename(plan!(%{name: "???"})) == "plano.json"
    end
  end

  describe "importação" do
    test "ida e volta preserva a estrutura e gera ids novos" do
      source = plan!(%{sounds: %{"plan" => "none"}})

      assert {:ok, imported} = roundtrip(source)

      assert imported.owner_key == "user:outro"
      assert imported.sounds == %{"plan" => "none"}
      assert Tree.duration_ms(imported.tree) == Tree.duration_ms(source.tree)
      assert Tree.step_count(imported.tree) == Tree.step_count(source.tree)
      assert imported.tree |> Tree.ancestors("foco") == []
    end

    test "nunca cria template, mesmo exportando um" do
      {:ok, template} =
        Plans.create_plan(@owner, %{name: "Modelo", tree: hiit_tree(), template: true})

      assert {:ok, imported} = roundtrip(template)
      refute imported.template
    end

    test "nome repetido ganha o sufixo de cópia" do
      source = plan!()
      doc = Transfer.export_json(source)

      assert {:ok, %{name: "HIIT - Copia 1"}} = Transfer.import_json(@owner, doc)
      assert {:ok, %{name: "HIIT - Copia 2"}} = Transfer.import_json(@owner, doc)
    end

    test "recusa JSON inválido" do
      assert {:error, ["O arquivo não é um JSON válido."]} = Transfer.import_json(@owner, "{nope")
    end

    test "recusa documento de outro formato ou de versão futura" do
      assert {:error, [msg]} = Transfer.import_map(@owner, %{"name" => "x", "tree" => []})
      assert msg =~ "não reconhecido"

      assert {:error, [msg]} =
               Transfer.import_map(@owner, %{"format" => "quiz_project.plan", "version" => 99})

      assert msg =~ "Versão"
    end

    test "recusa campos de tipo errado" do
      base = %{"format" => "quiz_project.plan", "version" => 1}

      assert {:error, [_]} =
               Transfer.import_map(@owner, Map.merge(base, %{"name" => 5, "tree" => []}))

      assert {:error, [_]} =
               Transfer.import_map(@owner, Map.merge(base, %{"name" => "x", "tree" => "nada"}))

      assert {:error, [_]} =
               Transfer.import_map(
                 @owner,
                 Map.merge(base, %{"name" => "x", "description" => 7, "tree" => []})
               )
    end

    test "recusa árvore inválida com mensagem em português e não cria nada" do
      base = %{"format" => "quiz_project.plan", "version" => 1, "name" => "Ruim"}

      cases = [
        {[], "ao menos um cronômetro"},
        {["lixo"], "Árvore inválida"},
        {[%{"kind" => "timer", "name" => "A", "color" => "blue", "duration_ms" => 10}],
         "Duração inválida"},
        {[%{"kind" => "timer", "name" => "A", "color" => "neon", "duration_ms" => 5_000}],
         "Cor inválida"},
        {[
           %{
             "kind" => "block",
             "name" => "B",
             "color" => "slate",
             "repeat" => 1,
             "children" => []
           }
         ], "ao menos um cronômetro"}
      ]

      for {tree, expected} <- cases do
        assert {:error, [msg]} = Transfer.import_map(@owner, Map.put(base, "tree", tree))
        assert msg =~ expected
      end

      assert Plans.list_plans(@owner) == []
    end

    test "ignora ids vindos de fora" do
      doc = %{
        "format" => "quiz_project.plan",
        "version" => 1,
        "name" => "Com ids",
        "tree" => [
          %{
            "id" => "repetido",
            "kind" => "timer",
            "name" => "A",
            "color" => "blue",
            "duration_ms" => 5_000
          },
          %{
            "id" => "repetido",
            "kind" => "timer",
            "name" => "B",
            "color" => "blue",
            "duration_ms" => 5_000
          }
        ]
      }

      assert {:ok, plan} = Transfer.import_map(@owner, doc)
      assert plan.tree |> Enum.map(& &1["id"]) |> Enum.uniq() |> length() == 2
    end
  end
end
