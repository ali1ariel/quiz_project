defmodule QuizProject.ClocksTest do
  use QuizProject.DataCase, async: true

  alias QuizProject.Clocks

  @owner "user:demo-owner"
  @now ~U[2026-12-20 15:00:00.000000Z]

  defp countdown(duration_ms \\ 10_000) do
    {:ok, clock} = Clocks.create_clock(@owner, %{mode: :countdown, duration_ms: duration_ms})
    clock
  end

  describe "create_clock/2" do
    test "countdown exige duração" do
      assert {:error, :duration_required} = Clocks.create_clock(@owner, %{mode: :countdown})
    end

    test "countup aceita duração omitida" do
      assert {:ok, clock} = Clocks.create_clock(@owner, %{mode: :countup})
      assert clock.status == :idle
      assert clock.duration_ms == nil
      assert clock.owner_key == @owner
    end
  end

  describe "som do contador" do
    test "o padrão gravado na coluna é o som de cronômetro dos planos e a contagem fica ativa" do
      clock = countdown()

      assert clock.sound == QuizProject.Plans.Sounds.defaults()["timer"]
      assert clock.mute_countdown == false
      assert {:ok, snapshot} = Clocks.snapshot(clock.id)
      assert snapshot.sound == clock.sound
      assert snapshot.mute_countdown == false
    end
  end

  describe "current/1" do
    test "cria um cronômetro parado na primeira vez e devolve o mesmo depois" do
      assert {:ok,
              %{status: :idle, mode: :countdown, duration_ms: 300_000, color: "blue"} = first} =
               Clocks.current(@owner)

      assert {:ok, %{id: id}} = Clocks.current(@owner)
      assert id == first.id
    end

    test "cada dono tem o seu" do
      {:ok, mine} = Clocks.current(@owner)
      {:ok, other} = Clocks.current("user:outro")

      refute mine.id == other.id
    end
  end

  describe "configure/2" do
    test "muda só o que foi enviado e publica o snapshot novo" do
      clock = countdown()
      Clocks.subscribe(clock.id)

      assert {:ok, %{name: "Foco", color: "green", sound: "bell", duration_ms: 10_000}} =
               Clocks.configure(clock.id, %{name: "  Foco ", color: "green", sound: "bell"})

      assert_receive {:clock_updated, %{name: "Foco", color: "green"}}

      assert {:ok, %{name: nil, mute_countdown: true}} =
               Clocks.configure(clock.id, %{name: "", mute_countdown: true})
    end

    test "troca de modo respeitando a duração" do
      clock = countdown()

      assert {:error, :duration_required} =
               Clocks.configure(clock.id, %{duration_ms: nil})

      assert {:ok, %{mode: :countup, duration_ms: nil}} =
               Clocks.configure(clock.id, %{mode: :countup, duration_ms: nil})
    end

    test "valores inválidos são recusados e nada muda" do
      clock = countdown()

      assert {:error, :invalid_sound} = Clocks.configure(clock.id, %{sound: "inexistente"})
      assert {:error, :invalid_color} = Clocks.configure(clock.id, %{color: "rosa"})

      assert {:error, :invalid_mute_countdown} =
               Clocks.configure(clock.id, %{mute_countdown: "sim"})

      assert {:error, :invalid_name} =
               Clocks.configure(clock.id, %{name: String.duplicate("a", 81)})

      {:ok, reloaded} = Clocks.get_clock(clock.id)

      assert {reloaded.sound, reloaded.color, reloaded.mute_countdown, reloaded.name} ==
               {"software-interface-start", "blue", false, nil}
    end

    test "só vale parado" do
      clock = countdown()
      {:ok, _} = Clocks.play(clock.id, now: @now)

      assert {:error, :not_idle} = Clocks.configure(clock.id, %{name: "Tarde demais"})

      {:ok, _} = Clocks.reset(clock.id, now: @now)
      assert {:ok, %{name: "Agora vai"}} = Clocks.configure(clock.id, %{name: "Agora vai"})
    end

    test "count-up com limite finaliza ao alcançá-lo" do
      {:ok, clock} = Clocks.create_clock(@owner, %{mode: :countup, duration_ms: 5_000})
      {:ok, _} = Clocks.play(clock.id, now: @now)

      assert {:ok, %{status: :finished, elapsed_ms: 5_000}} =
               Clocks.snapshot(clock.id, now: DateTime.add(@now, 8, :second))
    end
  end

  describe "play/pause/reset persistidos" do
    test "pause congela o snapshot e play retoma" do
      clock = countdown()
      assert {:ok, started} = Clocks.play(clock.id, now: @now)
      assert started.status == :running
      assert started.remaining_ms == 10_000

      pause_at = DateTime.add(@now, 3, :second)
      assert {:ok, paused} = Clocks.pause(clock.id, now: pause_at)
      assert paused.status == :paused
      assert paused.elapsed_ms == 3_000
      assert paused.remaining_ms == 7_000

      later = DateTime.add(pause_at, 20, :second)
      assert {:ok, still_paused} = Clocks.snapshot(clock.id, now: later)
      assert still_paused.status == :paused
      assert still_paused.remaining_ms == 7_000

      assert {:ok, resumed} = Clocks.play(clock.id, now: later)
      assert resumed.status == :running
      assert resumed.accumulated_ms == 3_000

      assert {:ok, reset} = Clocks.reset(clock.id, now: later)
      assert reset.status == :idle
      assert reset.elapsed_ms == 0
      assert reset.remaining_ms == 10_000
    end

    test "snapshot aplica finish preguiçoso no countdown vencido" do
      clock = countdown(5_000)
      assert {:ok, _} = Clocks.play(clock.id, now: @now)

      finished_at = DateTime.add(@now, 6, :second)
      assert {:ok, snapshot} = Clocks.snapshot(clock.id, now: finished_at)
      assert snapshot.status == :finished
      assert snapshot.remaining_ms == 0
      assert snapshot.elapsed_ms == 5_000

      {:ok, persisted} = Clocks.get_clock(clock.id)
      assert persisted.status == :finished
    end

    test "play e pause inválidos devolvem erro" do
      clock = countdown()
      assert {:error, :not_running} = Clocks.pause(clock.id, now: @now)
      assert {:ok, _} = Clocks.play(clock.id, now: @now)
      assert {:error, :already_running} = Clocks.play(clock.id, now: @now)
    end
  end

  describe "PubSub" do
    test "play e pause publicam o snapshot no tópico do contador" do
      clock = countdown()
      :ok = Clocks.subscribe(clock.id)

      assert {:ok, _} = Clocks.play(clock.id, now: @now)
      assert_receive {:clock_updated, %{id: id, status: :running}}
      assert id == clock.id

      pause_at = DateTime.add(@now, 1, :second)
      assert {:ok, _} = Clocks.pause(clock.id, now: pause_at)
      assert_receive {:clock_updated, %{id: ^id, status: :paused, elapsed_ms: 1_000}}
    end
  end

  describe "list_clocks/1" do
    test "lista só a chave pedida, mais recente primeiro" do
      first = countdown()
      {:ok, _other} = Clocks.create_clock("user:someone-else", %{mode: :countup})
      second = countdown(8_000)

      ids = Enum.map(Clocks.list_clocks(@owner), & &1.id)
      assert ids == [second.id, first.id]
    end
  end
end
