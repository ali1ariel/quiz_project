defmodule QuizProject.Plans.TimelineViews do
  @moduledoc """
  Visões da linha do tempo. É a única fonte dos nomes visuais: renomear uma
  visão é editar o `label` aqui; criar outra é acrescentar uma entrada.

    * `key`        - identificador estável (código e URL); não muda
    * `label`      - texto exibido
    * `segment`    - o que vira um segmento: `:timer` (cada cronômetro) ou
                     `:innermost_block` (cada repetição do bloco mais interno)
    * `color_from` - de onde vem a cor: `:timer` (cor cheia) ou `:block`
                     (cor do bloco, translúcida, com borda)
  """

  @views [
    %{key: :by_activity, label: "Por atividades", segment: :timer, color_from: :timer},
    %{key: :by_set, label: "Por conjunto", segment: :innermost_block, color_from: :block}
  ]

  def all, do: @views

  def default, do: hd(@views)

  @doc "Resolve a chave vinda da tela (texto) sem criar átomos."
  def fetch(key) when is_atom(key), do: Enum.find(@views, &(&1.key == key))

  def fetch(key) when is_binary(key), do: Enum.find(@views, &(Atom.to_string(&1.key) == key))

  def fetch(_), do: nil

  def fetch_or_default(key), do: fetch(key) || default()
end
