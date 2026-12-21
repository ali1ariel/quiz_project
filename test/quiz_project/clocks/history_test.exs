defmodule QuizProject.Clocks.HistoryTest do
  use QuizProject.DataCase, async: true

  alias QuizProject.Clocks

  @owner "user:historico"
  @now ~U[2026-12-20 15:00:00.000000Z]

  defp clock(attrs \\ %{mode: :countdown, duration_ms: 10_000}, owner \\ @owner) do
    {:ok, clock} = Clocks.create_clock(owner, attrs)
    clock
  end

  defp at(seconds), do: DateTime.add(@now, seconds, :second)

  describe "abrir" do
    test "o primeiro play abre uma sessão com a configuração do momento" do
      clock = clock()
      {:ok, _} = Clocks.configure(clock.id, %{name: "Estudo", color: "green"})
      {:ok, _} = Clocks.play(clock.id, now: @now)

      assert [session] = Clocks.list_sessions(@owner)
      assert session.clock_id == clock.id
      assert session.outcome == :in_progress
      assert session.name == "Estudo"
      assert session.color == "green"
      assert session.mode == :countdown
      assert session.planned_ms == 10_000
      assert session.started_at == @now
      assert session.ended_at == nil
      assert session.elapsed_ms == nil
    end

    test "pausar e retomar não abrem outra sessão" do
      clock = clock()
      {:ok, _} = Clocks.play(clock.id, now: @now)
      {:ok, _} = Clocks.pause(clock.id, now: at(3))
      {:ok, _} = Clocks.play(clock.id, now: at(5))

      assert [%{outcome: :in_progress}] = Clocks.list_sessions(@owner)
    end

    test "criar ou configurar sem dar play não gera sessão" do
      clock = clock()
      {:ok, _} = Clocks.configure(clock.id, %{name: "Só config"})

      assert [] = Clocks.list_sessions(@owner)
    end

    test "count-up sem limite guarda planned_ms nulo" do
      clock = clock(%{mode: :countup})
      {:ok, _} = Clocks.play(clock.id, now: @now)

      assert [%{mode: :countup, planned_ms: nil}] = Clocks.list_sessions(@owner)
    end
  end

  describe "concluir" do
    test "o fim preguiçoso grava o instante do vencimento, não o da leitura" do
      clock = clock()
      {:ok, _} = Clocks.play(clock.id, now: @now)
      {:ok, _} = Clocks.pause(clock.id, now: at(4))
      {:ok, _} = Clocks.play(clock.id, now: at(100))

      # Faltavam 6 s ao retomar em +100 s; o app só é aberto em +500 s.
      {:ok, %{status: :finished}} = Clocks.snapshot(clock.id, now: at(500))

      assert [session] = Clocks.list_sessions(@owner)
      assert session.outcome == :completed
      assert session.ended_at == at(106)
      assert session.elapsed_ms == 10_000
    end

    test "seek até a duração conclui na hora do seek" do
      clock = clock()
      {:ok, _} = Clocks.play(clock.id, now: @now)
      {:ok, %{status: :finished}} = Clocks.seek(clock.id, 10_000, now: at(2))

      assert [%{outcome: :completed, ended_at: ended_at, elapsed_ms: 10_000}] =
               Clocks.list_sessions(@owner)

      assert ended_at == at(2)
    end

    test "ler de novo o contador já concluído não altera a sessão" do
      clock = clock()
      {:ok, _} = Clocks.play(clock.id, now: @now)
      {:ok, _} = Clocks.snapshot(clock.id, now: at(20))
      [before] = Clocks.list_sessions(@owner)

      {:ok, _} = Clocks.snapshot(clock.id, now: at(60))

      assert [after_read] = Clocks.list_sessions(@owner)
      assert after_read.updated_at == before.updated_at
    end
  end

  describe "concluir antes do fim" do
    test "fecha como concluído com o decorrido real" do
      clock = clock()
      {:ok, _} = Clocks.play(clock.id, now: @now)
      {:ok, snapshot} = Clocks.conclude(clock.id, now: at(4))

      assert snapshot.status == :finished
      assert [session] = Clocks.list_sessions(@owner)
      assert session.outcome == :concluded
      assert session.ended_at == at(4)
      assert session.elapsed_ms == 4_000
    end

    test "pausado usa o acumulado, não o relógio" do
      clock = clock()
      {:ok, _} = Clocks.play(clock.id, now: @now)
      {:ok, _} = Clocks.pause(clock.id, now: at(3))
      {:ok, _} = Clocks.conclude(clock.id, now: at(60))

      assert [%{outcome: :concluded, elapsed_ms: 3_000}] = Clocks.list_sessions(@owner)
    end

    test "countdown que vence sozinho continua sendo concluído normal" do
      clock = clock()
      {:ok, _} = Clocks.play(clock.id, now: @now)
      {:ok, _} = Clocks.conclude(clock.id, now: at(20))

      assert [%{outcome: :completed, elapsed_ms: 10_000}] = Clocks.list_sessions(@owner)
    end

    test "sem execução em andamento não há o que concluir" do
      clock = clock()

      assert {:error, :not_active} = Clocks.conclude(clock.id, now: @now)
      assert Clocks.list_sessions(@owner) == []
    end
  end

  describe "parar" do
    test "reset de um contador rodando fecha como parado com o decorrido" do
      clock = clock()
      {:ok, _} = Clocks.play(clock.id, now: @now)
      {:ok, _} = Clocks.reset(clock.id, now: at(4))

      assert [session] = Clocks.list_sessions(@owner)
      assert session.outcome == :stopped
      assert session.ended_at == at(4)
      assert session.elapsed_ms == 4_000
    end

    test "reset de um contador pausado usa o acumulado" do
      clock = clock()
      {:ok, _} = Clocks.play(clock.id, now: @now)
      {:ok, _} = Clocks.pause(clock.id, now: at(3))
      {:ok, _} = Clocks.reset(clock.id, now: at(60))

      assert [%{outcome: :stopped, elapsed_ms: 3_000}] = Clocks.list_sessions(@owner)
    end

    test "reset parado ou depois de concluído não cria nem altera sessão" do
      clock = clock()
      {:ok, _} = Clocks.reset(clock.id, now: @now)
      assert [] = Clocks.list_sessions(@owner)

      {:ok, _} = Clocks.play(clock.id, now: @now)
      {:ok, _} = Clocks.snapshot(clock.id, now: at(20))
      {:ok, _} = Clocks.reset(clock.id, now: at(30))

      assert [%{outcome: :completed, elapsed_ms: 10_000}] = Clocks.list_sessions(@owner)
    end
  end

  describe "várias execuções do mesmo contador" do
    test "cada ciclo play até reset ou fim é uma sessão, a mais recente primeiro" do
      clock = clock()
      {:ok, _} = Clocks.play(clock.id, now: @now)
      {:ok, _} = Clocks.reset(clock.id, now: at(2))
      {:ok, _} = Clocks.play(clock.id, now: at(10))
      {:ok, _} = Clocks.snapshot(clock.id, now: at(30))
      {:ok, _} = Clocks.reset(clock.id, now: at(31))
      {:ok, _} = Clocks.play(clock.id, now: at(40))

      assert [
               %{outcome: :in_progress, started_at: s3},
               %{outcome: :completed, started_at: s2},
               %{outcome: :stopped, started_at: s1}
             ] = Clocks.list_sessions(@owner)

      assert [s1, s2, s3] == [@now, at(10), at(40)]
    end
  end

  describe "list_sessions/1" do
    test "isola por dono" do
      mine = clock()
      other = clock(%{mode: :countdown, duration_ms: 5_000}, "user:outro")
      {:ok, _} = Clocks.play(mine.id, now: @now)
      {:ok, _} = Clocks.play(other.id, now: @now)

      assert [%{owner_key: @owner}] = Clocks.list_sessions(@owner)
      assert [%{owner_key: "user:outro"}] = Clocks.list_sessions("user:outro")
    end
  end
end
