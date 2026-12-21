defmodule QuizProject.RoutinesTest do
  use QuizProject.DataCase, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Plans
  alias QuizProject.Priorities
  alias QuizProject.Routines

  defp user(label) do
    {:ok, user} =
      QuizProject.Accounts.register_user(
        %{
          email: "#{label}#{System.unique_integer([:positive])}@teste.com",
          password: "senha12345"
        },
        authorize?: false
      )

    user
  end

  defp plan_for(user, name) do
    {:ok, plan} = Plans.create_plan("user:#{user.id}", %{name: name, tree: hiit_tree()})
    plan
  end

  describe "rotinas" do
    test "cria, lista só as do dono e apaga" do
      dono = user("dono")
      outro = user("outro")

      {:ok, rotina} =
        Routines.create_routine(dono, %{name: "Dia de trabalho", instructions: "Planejar"})

      {:ok, _} = Routines.create_routine(outro, %{name: "Alheia"})

      assert [%{name: "Dia de trabalho"}] = Routines.list_routines(dono)
      assert {:error, :not_found} = Routines.get_routine(rotina.id, outro)
      assert {:error, :unauthorized} = Routines.delete_routine(rotina, outro)

      assert :ok = Routines.delete_routine(rotina, dono)
      assert Routines.list_routines(dono) == []
    end

    test "nome vazio ou longo demais é recusado" do
      dono = user("dono")

      assert {:error, _} = Routines.create_routine(dono, %{name: ""})
      assert {:error, _} = Routines.create_routine(dono, %{name: String.duplicate("a", 81)})
    end
  end

  describe "associações" do
    setup do
      dono = user("dono")
      {:ok, rotina} = Routines.create_routine(dono, %{name: "Dia de trabalho"})
      %{dono: dono, rotina: rotina}
    end

    test "com alvo e como espaço aberto, na ordem em que foram adicionadas", %{
      dono: dono,
      rotina: rotina
    } do
      plano = plan_for(dono, "Pomodoro")

      {:ok, _} =
        Routines.add_association(rotina, dono, %{
          type: :plan,
          plan_id: plano.id,
          description: "criar os pomodoros"
        })

      {:ok, _} =
        Routines.add_association(rotina, dono, %{type: :book, description: "livro a ser lido"})

      {:ok, rotina} = Routines.get_routine(rotina.id, dono)

      assert [com_alvo, aberto] = rotina.associations
      assert Routines.target_name(com_alvo) == "Pomodoro"
      assert aberto.type == :book
      assert Routines.target_name(aberto) == nil
    end

    test "descrição vazia é recusada", %{dono: dono, rotina: rotina} do
      assert {:error, _} = Routines.add_association(rotina, dono, %{type: :book, description: ""})
    end

    test "chave de alvo que não combina com o tipo é recusada", %{dono: dono, rotina: rotina} do
      plano = plan_for(dono, "Pomodoro")

      assert {:error, _} =
               Routines.add_association(rotina, dono, %{
                 type: :book,
                 plan_id: plano.id,
                 description: "tipo e alvo trocados"
               })
    end

    test "alvo de outra conta é recusado", %{dono: dono, rotina: rotina} do
      alheio = user("alheio")
      plano_alheio = plan_for(alheio, "Plano alheio")
      {:ok, categoria_alheia} = Priorities.create_category(alheio, %{name: "Alheia"})

      assert {:error, :unauthorized} =
               Routines.add_association(rotina, dono, %{
                 type: :plan,
                 plan_id: plano_alheio.id,
                 description: "x"
               })

      assert {:error, :unauthorized} =
               Routines.add_association(rotina, dono, %{
                 type: :category,
                 category_id: categoria_alheia.id,
                 description: "x"
               })
    end

    test "só o dono mexe nas associações da rotina", %{dono: dono, rotina: rotina} do
      outro = user("outro")

      assert {:error, :unauthorized} =
               Routines.add_association(rotina, outro, %{type: :book, description: "x"})

      {:ok, associacao} =
        Routines.add_association(rotina, dono, %{type: :book, description: "livro"})

      assert {:error, :unauthorized} = Routines.remove_association(associacao.id, outro)
      assert :ok = Routines.remove_association(associacao.id, dono)
      assert {:error, :not_found} = Routines.remove_association(associacao.id, dono)
    end

    test "apagar o alvo transforma a associação em espaço aberto", %{dono: dono, rotina: rotina} do
      plano = plan_for(dono, "Pomodoro")

      {:ok, _} =
        Routines.add_association(rotina, dono, %{
          type: :plan,
          plan_id: plano.id,
          description: "pomodoros"
        })

      Ash.destroy!(plano, authorize?: false)

      {:ok, rotina} = Routines.get_routine(rotina.id, dono)
      assert [%{type: :plan} = associacao] = rotina.associations
      assert Routines.target_name(associacao) == nil
    end

    test "plano e rotina se relacionam de muitos para muitos", %{dono: dono, rotina: rotina} do
      {:ok, outra} = Routines.create_routine(dono, %{name: "Estudo"})
      pomodoro = plan_for(dono, "Pomodoro")
      treino = plan_for(dono, "Treino")

      for {routine, plan} <- [{rotina, pomodoro}, {rotina, treino}, {outra, pomodoro}] do
        {:ok, _} =
          Routines.add_association(routine, dono, %{
            type: :plan,
            plan_id: plan.id,
            description: "usa #{plan.name}"
          })
      end

      {:ok, rotina} = Routines.get_routine(rotina.id, dono)
      {:ok, outra} = Routines.get_routine(outra.id, dono)

      assert rotina.associations |> Enum.map(& &1.plan_id) |> Enum.sort() ==
               Enum.sort([pomodoro.id, treino.id])

      assert Enum.map(outra.associations, & &1.plan_id) == [pomodoro.id]
    end

    test "opções de alvo trazem só o que é do usuário", %{dono: dono} do
      plano = plan_for(dono, "Pomodoro")
      plan_for(user("outro"), "Alheio")

      assert Routines.target_options(:plan, dono) == [{"Pomodoro", plano.id}]
    end
  end
end
