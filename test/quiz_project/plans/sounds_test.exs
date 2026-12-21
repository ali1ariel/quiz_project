defmodule QuizProject.Plans.SoundsTest do
  use ExUnit.Case, async: true

  alias QuizProject.Plans.Sounds

  test "cada posição tem um padrão próprio, todos do catálogo" do
    defaults = Sounds.defaults()
    ids = Enum.map(Sounds.catalog(), & &1.id)

    assert Enum.sort(Map.keys(defaults)) == Enum.sort(Sounds.slots())
    assert defaults |> Map.values() |> Enum.uniq() |> length() == length(Sounds.slots())
    assert Enum.all?(Map.values(defaults), &(&1 in ids))
  end

  test "o bip de contagem não é um alerta escolhível nem padrão de posição" do
    refute Sounds.countdown() in Enum.map(Sounds.catalog(), & &1.id)
    refute Sounds.countdown() in Map.values(Sounds.defaults())
    assert Sounds.sanitize(%{"timer" => Sounds.countdown()}) == %{}
  end

  test "resolve completa com o padrão e ignora lixo" do
    resolved =
      Sounds.resolve(%{
        "timer" => "bell",
        :plan => "software-interface-start",
        "block_6" => "bell",
        "x" => 1
      })

    assert resolved["timer"] == "bell"
    assert resolved["plan"] == "software-interface-start"
    assert resolved["block_1"] == Sounds.defaults()["block_1"]
    refute Map.has_key?(resolved, "block_6")
  end

  test "for_step: som do item, senão o padrão da posição; o plano usa o dele" do
    plan = %{"plan" => "bell"}

    assert Sounds.for_step(%{alert: "timer", alert_sound: "happy-bells"}, plan) == "happy-bells"

    assert Sounds.for_step(%{alert: "timer", alert_sound: nil}, plan) ==
             Sounds.defaults()["timer"]

    assert Sounds.for_step(%{alert: "block_2", alert_sound: nil}, plan) ==
             Sounds.defaults()["block_2"]

    assert Sounds.for_step(%{alert: "plan", alert_sound: nil}, plan) == "bell"
    assert Sounds.for_step(%{alert: "plan", alert_sound: nil}, %{}) == Sounds.defaults()["plan"]
  end

  test "sem som: é escolha válida, fica fora do catálogo e silencia a posição" do
    assert Sounds.valid?(Sounds.none())
    refute Sounds.none() in Enum.map(Sounds.catalog(), & &1.id)
    assert Sounds.sanitize(%{"plan" => Sounds.none()}) == %{"plan" => "none"}

    # Silêncio no item vence o padrão da posição; no plano, vence o padrão do plano.
    assert Sounds.for_step(%{alert: "timer", alert_sound: "none"}, %{}) == nil
    assert Sounds.for_step(%{alert: "block_1", alert_sound: "none"}, %{}) == nil
    assert Sounds.for_step(%{alert: "plan", alert_sound: nil}, %{"plan" => "none"}) == nil

    assert Sounds.playable("none") == nil
    assert Sounds.playable("bell") == "bell"
  end

  test "block_slot só aceita profundidade de 1 a 5" do
    assert Sounds.block_slot(5) == "block_5"
    assert_raise FunctionClauseError, fn -> Sounds.block_slot(6) end
    assert_raise FunctionClauseError, fn -> Sounds.block_slot(0) end
  end
end
