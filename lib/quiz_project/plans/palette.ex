defmodule QuizProject.Plans.Palette do
  @moduledoc """
  Cores de cronômetros e blocos. O plano guarda só a chave (`"blue"`); o
  hex e a transparência são regra de exibição, definidas aqui num único lugar.
  Os tons foram escolhidos para manter contraste (ver plano de cronômetros):
  azul, cinza e verde diferem também em luminosidade, não só em matiz.
  """

  @colors [
    {"blue", "Azul", {31, 79, 138}},
    {"green", "Verde", {63, 159, 104}},
    {"amber", "Âmbar", {138, 90, 10}},
    {"red", "Vermelho", {200, 60, 60}},
    {"gray", "Cinza", {107, 118, 132}},
    {"slate", "Ardósia", {59, 71, 86}}
  ]

  @keys Enum.map(@colors, &elem(&1, 0))

  @doc "Chaves válidas, na ordem de exibição."
  def keys, do: @keys

  def valid?(key), do: key in @keys

  def label(key) do
    case List.keyfind(@colors, key, 0) do
      {_, label, _} -> label
      nil -> "Cinza"
    end
  end

  @doc "Cor cheia, em hex."
  def hex(key) do
    {r, g, b} = rgb(key)

    "#" <>
      Enum.map_join([r, g, b], fn c ->
        c |> Integer.to_string(16) |> String.pad_leading(2, "0") |> String.downcase()
      end)
  end

  # Versões claras para traço e texto sobre fundo escuro: os tons de `@colors`
  # são pensados como preenchimento e perdem contraste no tema dark.
  @on_dark %{
    "blue" => "#6ea2ee",
    "green" => "#55c487",
    "amber" => "#e3a63f",
    "red" => "#ef7a7a",
    "gray" => "#a0abba",
    "slate" => "#7b8a9e"
  }

  @doc "Cor clara para traços e textos sobre o tema escuro."
  def on_dark(key), do: Map.get(@on_dark, key, @on_dark["gray"])

  @doc "Cor com transparência (`alpha` entre 0 e 1), para fundos de bloco."
  def rgba(key, alpha) do
    {r, g, b} = rgb(key)
    "rgba(#{r}, #{g}, #{b}, #{alpha})"
  end

  defp rgb(key) do
    case List.keyfind(@colors, key, 0) do
      {_, _, rgb} -> rgb
      nil -> {107, 118, 132}
    end
  end
end
