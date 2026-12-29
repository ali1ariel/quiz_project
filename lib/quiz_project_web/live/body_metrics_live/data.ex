defmodule QuizProjectWeb.BodyMetricsLive.Data do
  @moduledoc """
  Contas e textos da aba Saúde: séries do gráfico principal, cards, valores da
  data marcada e formatação.
  """
  alias QuizProject.BodyMetrics.Series

  # Sem o peso, que é o total, as três somam 100%.
  @lines [
    {:fat_mass, "Massa gorda", "var(--bm-fat)", nil},
    {:muscle_mass, "Massa muscular", "var(--bm-muscle)", nil},
    {:bone, "Massa óssea", "var(--bm-bone)", "6 4"},
    {:weight, "Peso", "var(--bm-weight)", "2 4"}
  ]

  # {campo, nome, unidade, casas decimais}
  @measures [
    {:weight, "Peso", "kg", 1},
    {:body_fat, "Gordura corporal", "%", 1},
    {:fat_mass, "Massa gorda", "kg", 2},
    {:muscle_mass, "Massa muscular", "kg", 2},
    {:bone, "Massa óssea", "kg", 1},
    {:water, "Água corporal", "%", 1},
    {:protein, "Proteína", "%", 1},
    {:visceral_fat, "Gordura visceral", "", 0},
    {:subcutaneous_fat, "Gordura subcutânea", "%", 1},
    {:bmi, "IMC", "", 1},
    {:bmr, "TMB", "kcal", 0},
    {:metabolic_age, "Idade metabólica", "anos", 0}
  ]

  @summary [
    {:weight, "Peso", "kg", 1},
    {:body_fat, "Gordura corporal", "%", 1},
    {:muscle_mass, "Massa muscular", "kg", 1},
    {:fat_mass, "Massa gorda", "kg", 1}
  ]

  @body_cards [:water, :protein, :subcutaneous_fat, :visceral_fat]
  @metabolism_cards [:bmr, :metabolic_age, :bmi]

  # A balança só registra inteiros: a média mostraria valores que não existem.
  @whole_numbers [:visceral_fat, :metabolic_age]

  # Para que lado a medida melhora; as demais melhoram caindo.
  @higher_is_better [:muscle_mass, :bone, :water, :protein, :bmr]

  @months ~w(jan fev mar abr mai jun jul ago set out nov dez)

  def measures, do: @measures
  def summary, do: @summary
  def body_cards, do: @body_cards
  def metabolism_cards, do: @metabolism_cards

  # Datas sempre em Brasília (UTC-3 fixo).
  defp local(m), do: DateTime.add(m.measured_at, -3, :hour)
  def local_date(m), do: m |> local() |> DateTime.to_date()
  def day_month(%Date{} = date), do: Calendar.strftime(date, "%d/%m")
  def day_month(m), do: m |> local_date() |> day_month()
  def date_time(m), do: Calendar.strftime(local(m), "%d/%m %H:%M")

  @doc "Intervalo por extenso, como \"15 nov – 15 dez 2026\"."
  def range_label(%Date{} = from, %Date{} = to) do
    first = "#{from.day} #{month(from)}"
    first = if from.year == to.year, do: first, else: "#{first} #{from.year}"
    "#{first} – #{to.day} #{month(to)} #{to.year}"
  end

  defp month(date), do: Enum.at(@months, date.month - 1)

  def count_label(1), do: "1 medição"
  def count_label(n), do: "#{n} medições"

  def format(nil, _unit, _decimals), do: "—"

  def format(value, unit, decimals) do
    text = number(value, decimals)
    if unit == "", do: text, else: "#{text} #{unit}"
  end

  def number(value, decimals) do
    (value / 1)
    |> :erlang.float_to_binary(decimals: decimals)
    |> String.replace(".", ",")
  end

  @doc "Variação de `start` até `value`, com sinal."
  def delta(value, start, _unit, _decimals) when is_nil(value) or is_nil(start), do: nil

  def delta(value, start, unit, decimals) do
    # Arredonda antes do sinal, para não sair "−0,0".
    diff = Float.round((value - start) / 1, decimals)

    sign =
      cond do
        diff > 0 -> "+"
        diff < 0 -> "−"
        true -> "±"
      end

    "#{sign}#{format(abs(diff), unit, decimals)}"
  end

  @doc "Se a medida melhorou ou piorou; `nil` sem diferença ou sem comparação."
  def tone(_key, value, start, _decimals) when is_nil(value) or is_nil(start), do: nil

  def tone(key, value, start, decimals) do
    # Arredonda como `delta/4`, para "±0,0" não ganhar cor.
    diff = Float.round((value - start) / 1, decimals)

    cond do
      diff == 0 -> nil
      diff > 0 == key in @higher_is_better -> :better
      true -> :worse
    end
  end

  @doc "Primeiro valor de cada métrica no intervalo: a base das variações."
  def start_values(visible) do
    Map.new(@measures, fn {key, _, _, _} ->
      {key, Enum.find_value(visible, &Series.value(&1, key))}
    end)
  end

  @doc """
  Valor da medição marcada e o ponto de partida de cada métrica; cada bloco
  formata a variação com as suas casas. Com `compare?` falso (uma medição só),
  não há partida.
  """
  def selected(row, start, compare?) do
    Map.new(@measures, fn {key, _, _, _} ->
      {key, %{value: row && Series.value(row, key), start: if(compare?, do: start[key])}}
    end)
  end

  @doc "Fatias da rosquinha: parte de cada massa na soma das três."
  def slices(row) do
    parts =
      for {key, name, color, _} <- @lines,
          key != :weight,
          value = row && Series.value(row, key),
          do: {name, color, value}

    total = parts |> Enum.map(&elem(&1, 2)) |> Enum.sum()

    {slices, _} =
      Enum.map_reduce(parts, 0.0, fn {name, color, value}, before ->
        share = if total > 0, do: value / total * 100, else: 0.0

        {%{
           name: name |> String.replace("Massa ", "") |> String.capitalize(),
           color: color,
           share: share,
           offset: -before
         }, before + share}
      end)

    slices
  end

  @doc "Valor de uma massa na unidade escolhida: kg ou parte do peso."
  def mass(m, key, "kg"), do: Series.value(m, key)

  def mass(m, key, "pct") do
    case Series.value(m, key) do
      nil -> nil
      kg -> kg / m.weight * 100
    end
  end

  @doc "Desenho e legenda do gráfico \"Massas e peso\"."
  def masses(visible, all, layout, %{hidden: hidden, unit: unit, view: view, average?: average?}) do
    # O peso é o total: em % seria sempre 100, e na pilha é o próprio topo.
    available =
      if unit == "pct" or view == "stacked",
        do: Enum.reject(@lines, &match?({:weight, _, _, _}, &1)),
        else: @lines

    shown = Enum.reject(available, fn {key, _, _, _} -> Atom.to_string(key) in hidden end)

    items =
      Enum.map(available, fn {key, name, color, _} ->
        id = Atom.to_string(key)
        %{key: key, id: id, name: name, color: color, on?: id not in hidden, toggle?: true}
      end)

    # Na pilha em kg o peso fica na lista, mas não há série para ligar.
    items =
      if view == "stacked" and unit == "kg" do
        total = %{
          key: :weight,
          id: "weight",
          name: "Peso",
          color: "var(--bm-weight)",
          on?: true,
          toggle?: false
        }

        items ++ [total]
      else
        items
      end

    drawing =
      if view == "stacked",
        do: stacked(shown, visible, all, layout, unit, average?),
        else: lines(shown, visible, all, layout, unit, average?)

    Map.put(drawing, :items, items)
  end

  defp lines(shown, visible, all, layout, unit, average?) do
    series =
      Enum.map(shown, fn {key, _, color, dash} ->
        {Series.points(visible, all, &mass(&1, key, unit), average?), color, dash,
         Atom.to_string(key)}
      end)

    scale = Series.scale(for({points, _, _, _} <- series, {_, v} <- points, do: v), 7, 0.1)

    paths =
      Enum.map(series, fn {points, color, dash, id} ->
        %{
          id: id,
          path: Series.line_path(points, layout, scale),
          dots: Series.dots_path(points, layout, scale),
          color: color,
          dash: dash
        }
      end)

    bridges =
      Enum.map_join(series, fn {points, _, _, _} -> Series.bridge_path(points, layout, scale) end)

    %{scale: scale, lines: paths, areas: [], bridges: bridges}
  end

  # Só entram as medições com todas as camadas visíveis.
  defp stacked(shown, visible, all, layout, unit, average?) do
    complete? = fn m -> Enum.all?(shown, fn {key, _, _, _} -> Series.value(m, key) end) end
    full = Enum.filter(all, complete?)
    measured = if shown == [], do: [], else: Enum.filter(visible, complete?)

    values =
      Enum.map(shown, fn {key, _, _, _} ->
        measured
        |> Series.points(full, &mass(&1, key, unit), average?)
        |> Enum.map(&elem(&1, 1))
      end)

    stacks = Enum.zip(measured, Enum.zip_with(values, & &1))
    top = stacks |> Enum.map(fn {_, v} -> Enum.sum(v) end) |> Enum.max(fn -> 100 end)
    max = if unit == "kg", do: ceil((top - 0.5) / 10) * 10, else: 100
    step = if unit == "kg", do: 10, else: 20
    scale = %{low: 0, high: max, marks: Enum.to_list(0..max//step)}

    areas =
      stacks
      |> Series.area_paths(layout, scale)
      |> Enum.zip_with(shown, fn path, {key, _, color, _} ->
        %{id: Atom.to_string(key), path: path, color: color}
      end)

    %{
      scale: scale,
      lines: [],
      areas: areas,
      bridges: Series.area_bridge_path(stacks, layout, scale)
    }
  end

  # Altura do desenho dos cards e distância mínima entre dois rótulos, em px.
  @card_chart_px 72
  @label_px 14

  @doc "Cards por métrica, com o valor mais recente do intervalo."
  def cards(visible, all, layout, average?) do
    latest = List.last(visible)

    Map.new(@body_cards ++ @metabolism_cards, fn key ->
      {^key, name, unit, decimals} = List.keyfind(@measures, key, 0)
      raw = for m <- visible, v = Series.value(m, key), v != nil, do: v
      current = latest && Series.value(latest, key)
      smooth? = average? and key not in @whole_numbers
      points = Series.points(visible, all, &Series.value(&1, key), smooth?)
      scale = card_scale(raw ++ Enum.map(points, &elem(&1, 1)))

      card = %{
        key: key,
        name: name,
        value: format(current, unit, decimals),
        note: if(latest && key == :subcutaneous_fat, do: subcutaneous_note(latest)),
        delta: card_delta(raw, unit, decimals),
        tone: card_tone(key, raw, decimals),
        refs: references(raw, current, scale, decimals),
        path: Series.line_path(points, layout, scale),
        bridges: Series.bridge_path(points, layout, scale),
        dots: Series.dots_path(points, layout, scale)
      }

      {key, card}
    end)
  end

  defp card_tone(key, [first, _ | _] = values, decimals),
    do: tone(key, List.last(values), first, decimals)

  defp card_tone(_key, _values, _decimals), do: nil

  # Sem folga: o menor valor encosta na base do desenho e o maior, no topo.
  defp card_scale(values) do
    case Enum.min_max(values, fn -> {0, 0} end) do
      {same, same} -> %{low: same - 1, high: same + 1}
      {low, high} -> %{low: low, high: high}
    end
  end

  # Linhas de referência: máximo, mínimo e, se não for nenhum dos dois, o atual.
  # Quando o atual é um dos extremos, é o extremo que leva o destaque.
  defp references([], _current, _scale, _decimals), do: []

  defp references(raw, current, scale, decimals) do
    {low, high} = Enum.min_max(raw)
    px = fn value -> Series.y(scale, value) / 300 * @card_chart_px end

    reference = fn value, current?, at ->
      %{y: Series.y(scale, value), top: at, text: number(value, decimals), current?: current?}
    end

    ends =
      [high, low]
      |> Enum.uniq_by(&number(&1, decimals))
      |> Enum.map(fn value ->
        current? = current != nil and number(value, decimals) == number(current, decimals)
        reference.(value, current?, px.(value))
      end)

    if current && not Enum.any?(ends, & &1.current?) do
      # O rótulo se afasta dos extremos para não encavalar; a linha fica no valor.
      at = current |> px.() |> max(px.(high) + @label_px) |> min(px.(low) - @label_px)
      ends ++ [reference.(current, true, at)]
    else
      ends
    end
  end

  defp card_delta([first, _ | _] = values, unit, decimals),
    do: delta(List.last(values), first, unit, decimals)

  defp card_delta(_values, _unit, _decimals), do: nil

  defp subcutaneous_note(row) do
    case Series.value(row, :subcutaneous_mass) do
      nil ->
        nil

      kg ->
        if(Series.estimated_subcutaneous?(row), do: "≈ ", else: "") <> format(kg, "kg", 2)
    end
  end
end
