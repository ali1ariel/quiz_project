defmodule QuizProject.BodyMetrics.Series do
  @moduledoc """
  Contas dos gráficos da aba Saúde. O eixo X vai de 0 a 1000 e o Y de 0 a 300.
  Pausas de 14 dias ou mais viram um vão curto, atravessado só por uma ligação.
  """
  @break_seconds 14 * 86_400
  @average_seconds 7 * 86_400
  # Proporção que o RelaxFit usava sobre a gordura corporal; o openScale não envia.
  @subcutaneous_share 0.713

  @doc "Valor de uma métrica numa medição, incluindo as massas derivadas. `nil` se faltar."
  def value(m, :fat_mass), do: share(m.weight, m.body_fat)
  def value(m, :muscle_mass), do: m.muscle_mass || share(m.weight, m.muscle)

  def value(%{subcutaneous_fat: nil, body_fat: fat}, :subcutaneous_fat) when is_number(fat),
    do: fat * @subcutaneous_share

  def value(m, :subcutaneous_mass), do: share(m.weight, value(m, :subcutaneous_fat))
  def value(m, key), do: Map.fetch!(m, key)

  @doc "A gordura subcutânea desta medição é calculada, não veio da balança."
  def estimated_subcutaneous?(m), do: is_nil(m.subcutaneous_fat) and is_number(m.body_fat)

  defp share(weight, pct) when is_number(pct), do: weight * pct / 100
  defp share(_weight, _pct), do: nil

  @doc """
  Pontos `{medição, valor}` das medições visíveis. Com `average?`, cada valor é
  a média dos 7 dias anteriores, contando medições fora do intervalo (`all`).
  """
  def points(visible, all, fun, average?) do
    for m <- visible, raw = fun.(m), not is_nil(raw) do
      {m, if(average?, do: average(all, m, fun), else: raw)}
    end
  end

  defp average(all, %{measured_at: at}, fun) do
    values =
      for m <- all,
          diff = DateTime.diff(at, m.measured_at),
          diff >= 0 and diff < @average_seconds,
          value = fun.(m),
          not is_nil(value),
          do: value

    Enum.sum(values) / length(values)
  end

  @doc "Divide o eixo X em trechos contínuos, separados por vãos curtos nas pausas longas."
  def layout([]), do: %{segments: [], holes: []}

  def layout(measurements) do
    spans =
      measurements
      |> Enum.map(&DateTime.to_unix(&1.measured_at))
      |> Enum.chunk_while(
        nil,
        fn
          t, nil -> {:cont, {t, t}}
          t, {from, to} when t - to < @break_seconds -> {:cont, {from, t}}
          t, span -> {:cont, span, {t, t}}
        end,
        fn span -> {:cont, span, nil} end
      )

    count = length(spans)
    gap = if count > 1, do: min(6, 300 / (count - 1)), else: 0
    room = 1000 - gap * (count - 1)
    widths = widths(spans, room, min(6, room / count))

    {segments, _x} =
      spans
      |> Enum.zip(widths)
      |> Enum.map_reduce(0, fn {{from, to}, width}, x ->
        {%{from: from, to: to, x: x, width: width}, x + width + gap}
      end)

    holes =
      segments
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map(fn [a, b] ->
        %{from: a.x + a.width, to: b.x}
      end)

    %{segments: segments, holes: holes}
  end

  # Proporcional à duração, mas nenhum trecho fica mais estreito que `floor`.
  defp widths(spans, room, floor) do
    durations = Enum.map(spans, fn {from, to} -> max(to - from, 86_400) end)
    widths(durations, room, floor, MapSet.new())
  end

  defp widths(durations, room, floor, small) do
    indexed = Enum.with_index(durations)
    free = room - MapSet.size(small) * floor
    total = Enum.sum(for {d, i} <- indexed, i not in small, do: d)

    narrow =
      for {d, i} <- indexed, i not in small, free * d / total < floor, into: MapSet.new(), do: i

    if MapSet.size(narrow) == 0 do
      Enum.map(indexed, fn {d, i} -> if i in small, do: floor, else: free * d / total end)
    else
      widths(durations, room, floor, MapSet.union(small, narrow))
    end
  end

  def segment(%{segments: segments}, m) do
    t = DateTime.to_unix(m.measured_at)
    Enum.find(segments, &(t >= &1.from and t <= &1.to))
  end

  def x(layout, m) do
    case segment(layout, m) do
      %{from: same, to: same} = s ->
        s.x + s.width / 2

      s ->
        s.x + (DateTime.to_unix(m.measured_at) - s.from) / (s.to - s.from) * s.width
    end
  end

  @doc "Escala Y com marcas \"redondas\" cobrindo os valores, em cerca de `parts` partes."
  def scale([], _parts, _min_step), do: %{low: 0, high: 1, marks: []}

  def scale(values, parts, min_step) do
    {min, max} = Enum.min_max(values)
    raw = Enum.max([(max - min) / parts, min_step])
    magnitude = :math.pow(10, floor(:math.log10(raw)))

    step =
      [1, 2, 2.5, 5, 10, 20]
      |> Enum.map(&(&1 * magnitude))
      |> Enum.find(&(&1 >= raw - 1.0e-9))

    low = floor(min / step + 1.0e-9) * step
    high = ceil(max / step - 1.0e-9) * step
    {low, high} = if high - low < step / 2, do: {low - step, high + step}, else: {low, high}
    marks = for i <- 0..round((high - low) / step), do: low + i * step

    %{low: low, high: high, marks: marks}
  end

  def y(%{low: low, high: high}, value), do: 300 - (value - low) / (high - low) * 300

  @doc "Caminho SVG de uma linha; não atravessa as pausas."
  def line_path([], _layout, _scale), do: ""

  def line_path(points, layout, scale) do
    points
    |> Enum.chunk_by(fn {m, _} -> segment(layout, m) end)
    |> Enum.map_join(fn run ->
      [first | rest] = Enum.map(run, fn {m, v} -> coords(x(layout, m), y(scale, v)) end)
      # Leitura isolada não tem linha: é marcada por `dots_path/3`.
      if rest == [], do: "", else: "M#{first}L#{Enum.join(rest, "L")}"
    end)
  end

  @doc """
  Pontos das leituras isoladas entre duas pausas. São traços de comprimento
  quase nulo, que a ponta arredondada do traço desenha como bolinhas.
  """
  def dots_path(points, layout, scale) do
    points
    |> Enum.chunk_by(fn {m, _} -> segment(layout, m) end)
    |> Enum.map_join(fn
      [{m, v}] -> "M#{coords(x(layout, m), y(scale, v))}h0.01"
      _run -> ""
    end)
  end

  @doc "Ligações sobre as pausas: do último ponto de um trecho ao primeiro do seguinte."
  def bridge_path(points, layout, scale) do
    points
    |> Enum.chunk_by(fn {m, _} -> segment(layout, m) end)
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.map_join(fn [before, [{m, v} | _]] ->
      {last, value} = List.last(before)

      "M#{coords(x(layout, last), y(scale, value))}L#{coords(x(layout, m), y(scale, v))}"
    end)
  end

  @doc "Ligações sobre as pausas no topo de cada camada das áreas empilhadas."
  def area_bridge_path([], _layout, _scale), do: ""

  def area_bridge_path([{_, parts} | _] = stacks, layout, scale) do
    runs =
      stacks
      |> Enum.map(fn {m, parts} -> {m, Enum.scan(parts, &(&1 + &2))} end)
      |> Enum.chunk_by(fn {m, _} -> segment(layout, m) end)
      |> Enum.chunk_every(2, 1, :discard)

    for index <- 0..(length(parts) - 1), [before, following] <- runs, into: "" do
      pick = &Enum.at(&1, index)

      "M#{List.last(edge(before, layout, scale, pick))}L#{hd(edge(following, layout, scale, pick))}"
    end
  end

  @doc """
  Áreas empilhadas. `stacks` é `[{medição, [parte1, parte2, ...]}]`; devolve um
  caminho por parte, na mesma ordem.
  """
  def area_paths([], _layout, _scale), do: []

  def area_paths([{_, parts} | _] = stacks, layout, scale) do
    runs =
      stacks
      |> Enum.map(fn {m, parts} -> {m, Enum.scan(parts, &(&1 + &2))} end)
      |> Enum.chunk_by(fn {m, _} -> segment(layout, m) end)

    for index <- 0..(length(parts) - 1) do
      Enum.map_join(runs, fn run ->
        top = edge(run, layout, scale, &Enum.at(&1, index))

        bottom =
          edge(run, layout, scale, &if(index == 0, do: scale.low, else: Enum.at(&1, index - 1)))

        "M" <> Enum.join(top ++ Enum.reverse(bottom), "L") <> "Z"
      end)
    end
  end

  # Um trecho de um ponto só ocupa a largura inteira do trecho.
  defp edge([{m, tops}] = _run, layout, scale, pick) do
    s = segment(layout, m)
    height = y(scale, pick.(tops))

    if s.from == s.to,
      do: [coords(s.x, height), coords(s.x + s.width, height)],
      else: [coords(x(layout, m), height)]
  end

  defp edge(run, layout, scale, pick) do
    Enum.map(run, fn {m, tops} -> coords(x(layout, m), y(scale, pick.(tops))) end)
  end

  defp coords(x, y), do: "#{fixed(x)} #{fixed(y)}"

  def fixed(number), do: :erlang.float_to_binary(number / 1, decimals: 1)
end
