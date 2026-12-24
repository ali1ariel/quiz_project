defmodule QuizProject.Plans.ProgressTest do
  use ExUnit.Case, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.Progress
  alias QuizProject.Plans.Tree

  # Série ×5 > Tabata (Foco 40s, Pausa 20s), depois Descanso 2min: 11 etapas.
  setup do
    %{steps: steps} = Flatten.run(hiit_tree())
    %{steps: steps}
  end

  describe "locate/2" do
    test "início de etapa pertence à etapa que começa", %{steps: steps} do
      assert %{index: 1, step_elapsed: 0, step_remaining: 20_000} = Progress.locate(steps, 40_000)
    end

    test "meio de etapa devolve decorrido e restante", %{steps: steps} do
      assert %{index: 0, step_elapsed: 13_000, step_remaining: 27_000} =
               Progress.locate(steps, 13_000)
    end

    test "no total do plano não há etapa", %{steps: steps} do
      assert Progress.locate(steps, 420_000) == nil
      assert Progress.locate(steps, 999_999) == nil
    end
  end

  describe "destinos" do
    test "próxima leva ao fim da etapa atual", %{steps: steps} do
      assert Progress.next_target(steps, 13_000) == 40_000
      assert Progress.next_target(steps, 300_000 + 5_000) == 420_000
    end

    test "anterior depois de 3s reinicia a etapa; antes volta à anterior", %{steps: steps} do
      assert Progress.previous_target(steps, 60_000 + 10_000) == 60_000
      assert Progress.previous_target(steps, 60_000 + 2_000) == 40_000
      assert Progress.previous_target(steps, 1_000) == 0
    end

    test "start_of fora do intervalo cai no total", %{steps: steps} do
      assert Progress.start_of(steps, 2) == 60_000
      assert Progress.start_of(steps, 99) == 420_000
    end
  end

  describe "next_pause/2 e at_auto_pause?/2" do
    test "sem nenhum cronômetro marcado não há parada", %{steps: steps} do
      assert Progress.next_pause(steps, 0) == nil
      refute Progress.at_auto_pause?(steps, 40_000)
    end

    test "fim do próximo cronômetro marcado, dali para a frente" do
      %{steps: steps} =
        hiit_tree() |> Tree.put_field("pausa", "pause_at_end", true) |> Flatten.run()

      # Pausa termina em 60s, 120s, 180s... (uma vez por volta da Série).
      assert Progress.next_pause(steps, 0) == 60_000
      assert Progress.next_pause(steps, 60_000) == 120_000
      # A última Pausa fecha em 300s; depois dela só resta o Descanso.
      assert Progress.next_pause(steps, 300_000) == nil

      assert Progress.at_auto_pause?(steps, 60_000)
      refute Progress.at_auto_pause?(steps, 40_000)
    end

    test "parada no fim do plano não conta: ali a execução termina" do
      %{steps: steps} =
        hiit_tree() |> Tree.put_field("descanso", "pause_at_end", true) |> Flatten.run()

      assert Progress.next_pause(steps, 0) == nil
      refute Progress.at_auto_pause?(steps, 420_000)
    end
  end

  describe "queue/1 e path_label/1" do
    test "cabeçalho muda a cada volta do bloco", %{steps: steps} do
      queue = Progress.queue(steps)
      headers = for %{kind: :header, label: label} <- queue, do: label

      assert hd(headers) == "Série · volta 1 de 5 › Tabata"
      assert length(headers) == 5
      assert Enum.count(queue, &(&1.kind == :step)) == 11
    end

    test "etapa na raiz não tem rótulo", %{steps: steps} do
      assert Progress.path_label(List.last(steps)) == nil
    end
  end
end
