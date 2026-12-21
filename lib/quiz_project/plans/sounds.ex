defmodule QuizProject.Plans.Sounds do
  @moduledoc """
  Sons de alerta de um plano. Cada fim de etapa toca um único alerta, o do
  nível mais alto que terminou ali (ver `QuizProject.Plans.Flatten`).

  Posições (`slot`): `"timer"`, `"block_1"` a `"block_5"` (profundidade do
  bloco; 1 é o mais externo) e `"plan"`. O som de um cronômetro ou bloco é
  campo do próprio item (`"sound"` no nó); sem ele vale o padrão da posição
  (`defaults/0`). Só o fim do plano, que não é um nó, é guardado no plano
  (`Plan.sounds`, chave `"plan"`).
  """

  @max_depth 5
  @block_slots Enum.map(1..@max_depth, &"block_#{&1}")
  @slots ["timer"] ++ @block_slots ++ ["plan"]

  # Um id por arquivo em `priv/static/audio/<id>.mp3`.
  @catalog [
    %{id: "software-interface-start", label: "Software interface start"},
    %{id: "happy-bells", label: "Happy bells"},
    %{id: "bell", label: "Bell"},
    %{id: "arabian-mystery-harp", label: "Arabian mystery harp"},
    %{id: "clear-announce-tones", label: "Clear announce tones"},
    %{id: "uplifting-flute", label: "Uplifting flute"},
    %{id: "wrong-answer-fail", label: "Wrong answer fail"},
    %{id: "melodical-flute-music", label: "Melodical flute music"}
  ]
  @sound_ids Enum.map(@catalog, & &1.id)

  # Escolha explícita de silêncio: a posição não toca nada (diferente de
  # "padrão", que é não escolher). Não é um arquivo, então fica fora do catálogo.
  @none "none"
  @choices [@none | @sound_ids]

  # Bip da contagem regressiva (3 últimos segundos, um por segundo). Fica fora
  # do catálogo: não é um alerta de fim de etapa nem é escolhido pelo usuário.
  @countdown "correct-answer-tone"

  # Quanto mais externo o nível, mais longo e marcante o som. O fim do plano,
  # que não tem etapa seguinte para sobrepor, fica com o mais longo.
  @defaults %{
    "timer" => "software-interface-start",
    "block_5" => "happy-bells",
    "block_4" => "bell",
    "block_3" => "arabian-mystery-harp",
    "block_2" => "clear-announce-tones",
    "block_1" => "uplifting-flute",
    "plan" => "melodical-flute-music"
  }

  def slots, do: @slots
  def catalog, do: @catalog
  def defaults, do: @defaults
  def countdown, do: @countdown
  def none, do: @none

  @doc "Posição de alerta de um bloco na profundidade `depth` (1 a #{@max_depth})."
  def block_slot(depth) when depth in 1..@max_depth, do: "block_#{depth}"

  @doc "O id é um som do catálogo ou `none` (sem som)?"
  def valid?(id), do: id in @choices

  @doc """
  Som que toca no fim de uma etapa de `QuizProject.Plans.Flatten`: o do item
  que fechou (cronômetro ou bloco) ou, sem escolha, o padrão da posição. O
  fim do plano usa o som guardado no plano. `nil` = silêncio (`none`).
  """
  def for_step(%{alert: "plan"}, plan_sounds), do: playable(resolve(plan_sounds)["plan"])

  def for_step(%{alert: slot, alert_sound: sound}, _plan_sounds),
    do: playable(sound || @defaults[slot])

  @doc "Id do arquivo a tocar, ou `nil` quando a escolha é ficar em silêncio."
  def playable(@none), do: nil
  def playable(id), do: id

  @doc "Escolhas do plano completadas com o padrão."
  def resolve(chosen) when is_map(chosen), do: Map.merge(@defaults, sanitize(chosen))
  def resolve(_), do: @defaults

  @doc "Descarta posições e sons desconhecidos; aceita chaves atom ou string."
  def sanitize(chosen) when is_map(chosen) do
    for {slot, sound} <- chosen,
        slot = to_string(slot),
        slot in @slots,
        is_binary(sound),
        sound in @choices,
        into: %{},
        do: {slot, sound}
  end

  def sanitize(_), do: %{}
end
