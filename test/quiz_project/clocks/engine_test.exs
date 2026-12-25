defmodule QuizProject.Clocks.EngineTest do
  use ExUnit.Case, async: true

  alias QuizProject.Clocks.Engine

  @now ~U[2026-12-20 15:00:00.000000Z]

  defp clock(attrs) do
    Map.merge(
      %{
        mode: :countdown,
        status: :idle,
        duration_ms: 10_000,
        accumulated_ms: 0,
        running_since: nil
      },
      attrs
    )
  end

  describe "elapsed_ms/2 e remaining_ms/2" do
    test "idle fica em zero" do
      c = clock(%{})
      assert Engine.elapsed_ms(c, @now) == 0
      assert Engine.remaining_ms(c, @now) == 10_000
    end

    test "running soma o intervalo desde running_since" do
      c = clock(%{status: :running, running_since: DateTime.add(@now, -3, :second)})
      assert Engine.elapsed_ms(c, @now) == 3_000
      assert Engine.remaining_ms(c, @now) == 7_000
    end

    test "paused congela o acumulado" do
      c = clock(%{status: :paused, accumulated_ms: 4_000})
      later = DateTime.add(@now, 30, :second)
      assert Engine.elapsed_ms(c, later) == 4_000
      assert Engine.remaining_ms(c, later) == 6_000
    end

    test "countup sem duração não tem remaining" do
      c = clock(%{mode: :countup, duration_ms: nil, status: :running, running_since: @now})
      assert Engine.remaining_ms(c, DateTime.add(@now, 2, :second)) == nil
      assert Engine.elapsed_ms(c, DateTime.add(@now, 2, :second)) == 2_000
    end
  end

  describe "play/2 e pause/2" do
    test "play em idle começa do zero" do
      assert {:ok, attrs} = Engine.play(clock(%{}), @now)
      assert attrs.status == :running
      assert attrs.accumulated_ms == 0
      assert attrs.running_since == @now
    end

    test "pause congela o decorrido e play retoma sem perder o acumulado" do
      running = clock(%{status: :running, running_since: DateTime.add(@now, -2500, :millisecond)})
      assert {:ok, paused} = Engine.pause(running, @now)
      assert paused.status == :paused
      assert paused.accumulated_ms == 2_500
      assert paused.running_since == nil

      paused_clock = clock(paused)
      resume_at = DateTime.add(@now, 10, :second)
      assert {:ok, resumed} = Engine.play(paused_clock, resume_at)
      assert resumed.status == :running
      assert resumed.accumulated_ms == 2_500
      assert resumed.running_since == resume_at

      after_resume = clock(Map.merge(paused, resumed))
      assert Engine.elapsed_ms(after_resume, DateTime.add(resume_at, 500, :millisecond)) == 3_000

      assert Engine.remaining_ms(after_resume, DateTime.add(resume_at, 500, :millisecond)) ==
               7_000
    end

    test "play em running e pause fora de running são erros explícitos" do
      running = clock(%{status: :running, running_since: @now})
      assert {:error, :already_running} = Engine.play(running, @now)
      assert {:error, :not_running} = Engine.pause(clock(%{}), @now)

      assert {:error, :finished} =
               Engine.play(clock(%{status: :finished, accumulated_ms: 10_000}), @now)
    end
  end

  describe "pausa automática" do
    defp armed(elapsed_s, at_ms) do
      clock(%{
        status: :running,
        duration_ms: 10_000,
        running_since: DateTime.add(@now, -elapsed_s, :second),
        auto_pause_at_ms: at_ms
      })
    end

    test "antes da marca nada acontece" do
      c = armed(2, 4_000)
      assert Engine.due_auto_pause(c, @now) == nil
      assert Engine.pending(c, @now) == :unchanged
      assert Engine.snapshot(c, @now).status == :running
    end

    test "alcançada a marca, o contador está pausado nela — não onde o relógio chegou" do
      c = armed(7, 4_000)

      assert Engine.due_auto_pause(c, @now) == 4_000
      assert {:auto_paused, attrs} = Engine.pending(c, @now)

      assert attrs == %{
               status: :paused,
               accumulated_ms: 4_000,
               running_since: nil,
               auto_pause_at_ms: nil
             }

      snapshot = Engine.snapshot(c, @now)
      assert snapshot.status == :paused
      assert snapshot.elapsed_ms == 4_000
      assert snapshot.remaining_ms == 6_000
    end

    test "play retoma da marca e desarma; pause e conclude congelam nela" do
      c = armed(7, 4_000)

      assert {:ok, %{status: :running, accumulated_ms: 4_000, auto_pause_at_ms: nil}} =
               Engine.play(c, @now)

      assert {:ok, %{status: :paused, accumulated_ms: 4_000}} = Engine.pause(c, @now)
      assert {:ok, %{status: :finished, accumulated_ms: 4_000}} = Engine.conclude(c, @now)
    end

    test "marca no fim (ou além) do countdown não pausa: o contador termina" do
      c = armed(11, 10_000)

      assert Engine.due_auto_pause(c, @now) == nil
      assert {:finished, %{accumulated_ms: 10_000}} = Engine.pending(c, @now)
    end

    test "pausado ou parado, a marca não tem efeito" do
      c = clock(%{status: :paused, accumulated_ms: 9_000, auto_pause_at_ms: 4_000})

      assert Engine.due_auto_pause(c, @now) == nil
      assert Engine.snapshot(c, @now).status == :paused
      assert Engine.snapshot(c, @now).elapsed_ms == 9_000
    end
  end

  describe "countdown finish e reset" do
    test "countdown vencido é detectado e pending congela na duração" do
      running =
        clock(%{
          status: :running,
          running_since: DateTime.add(@now, -10, :second)
        })

      assert Engine.expired?(running, @now)
      assert {:finished, attrs} = Engine.pending(running, @now)
      assert attrs.status == :finished
      assert attrs.accumulated_ms == 10_000

      snapshot = Engine.snapshot(running, @now)
      assert snapshot.status == :finished
      assert snapshot.remaining_ms == 0
      assert snapshot.elapsed_ms == 10_000
    end

    test "pause em countdown vencido finaliza em vez de pausar" do
      running = clock(%{status: :running, running_since: DateTime.add(@now, -12, :second)})
      assert {:ok, attrs} = Engine.pause(running, @now)
      assert attrs.status == :finished
    end

    test "reset volta a idle de qualquer estado e desarma a pausa automática" do
      paused = clock(%{status: :paused, accumulated_ms: 4_000, auto_pause_at_ms: 2_000})
      assert {:ok, attrs} = Engine.reset(paused, @now)

      assert attrs == %{
               status: :idle,
               accumulated_ms: 0,
               running_since: nil,
               auto_pause_at_ms: nil,
               pause_overrides: %{}
             }
    end
  end

  describe "seek/3" do
    test "running mantém o estado e reancora em now" do
      c = clock(%{status: :running, running_since: DateTime.add(@now, -3, :second)})

      assert {:ok, %{status: :running, accumulated_ms: 6_000, running_since: @now}} =
               Engine.seek(c, 6_000, @now)
    end

    test "paused continua pausado no novo ponto" do
      c = clock(%{status: :paused, accumulated_ms: 1_000})

      assert {:ok, %{status: :paused, accumulated_ms: 5_000, running_since: nil}} =
               Engine.seek(c, 5_000, @now)
    end

    test "alcançar a duração finaliza; negativo vira zero" do
      c = clock(%{status: :paused, accumulated_ms: 1_000})

      assert {:ok, %{status: :finished, accumulated_ms: 10_000}} = Engine.seek(c, 10_000, @now)
      assert {:ok, %{accumulated_ms: 0}} = Engine.seek(c, -50, @now)
    end

    test "idle e finished não aceitam seek" do
      assert {:error, :not_active} = Engine.seek(clock(%{}), 1_000, @now)
      assert {:error, :not_active} = Engine.seek(clock(%{status: :finished}), 1_000, @now)
    end
  end

  describe "conclude" do
    test "rodando guarda o decorrido real, sem chegar à duração" do
      running = clock(%{status: :running, accumulated_ms: 2_000, running_since: @now})

      assert {:ok, %{status: :finished, accumulated_ms: 5_000, running_since: nil}} =
               Engine.conclude(running, DateTime.add(@now, 3, :second))
    end

    test "pausado conclui com o acumulado" do
      paused = clock(%{status: :paused, accumulated_ms: 4_000})

      assert {:ok, %{status: :finished, accumulated_ms: 4_000}} = Engine.conclude(paused, @now)
    end

    test "countdown já vencido conclui na duração, como um fim normal" do
      running = clock(%{status: :running, accumulated_ms: 0, running_since: @now})

      assert {:ok, %{status: :finished, accumulated_ms: 10_000}} =
               Engine.conclude(running, DateTime.add(@now, 99, :second))
    end

    test "parado ou já concluído não conclui" do
      assert {:error, :not_active} = Engine.conclude(clock(%{status: :idle}), @now)
      assert {:error, :not_active} = Engine.conclude(clock(%{status: :finished}), @now)
    end
  end
end
