defmodule QuizProject.BodyMetrics.Csv do
  @moduledoc """
  Leitura de CSV no formato de exportação do openScale: colunas `DATE` e `TIME`
  (ou `dateTime`) no horário de Brasília e uma coluna por métrica. Colunas
  desconhecidas são ignoradas.
  """
  alias QuizProject.BodyMetrics.Measurement

  @columns Map.new(Measurement.metrics(), &{&1 |> Atom.to_string() |> String.upcase(), &1})
           |> Map.put("MUSCLE_MASS_KG", :muscle_mass)

  # Brasília é UTC-3 fixo (ver `QuizProject.Priorities.Clock`).
  @utc_offset_hours 3

  def parse(content) when is_binary(content) do
    with true <- String.valid?(content) || {:error, "O arquivo não é um CSV de texto."},
         [header | lines] <- rows(String.trim_leading(content, "\uFEFF")),
         header = Enum.map(header, &(&1 |> String.trim() |> String.upcase())),
         :ok <- check_header(header),
         {:ok, parsed} <- parse_lines(header, lines) do
      grouped = Enum.group_by(parsed, & &1.measured_at)

      # No mesmo minuto vale a linha mais completa.
      {measurements, weight_only} =
        grouped
        |> Enum.map(fn {_at, same} -> Enum.max_by(same, &map_size/1) end)
        |> Enum.sort_by(& &1.measured_at, DateTime)
        |> Enum.split_with(&Measurement.composition?/1)

      {:ok,
       %{
         measurements: measurements,
         merged: length(parsed) - map_size(grouped),
         weight_only: length(weight_only)
       }}
    else
      [] -> {:error, "O arquivo está vazio."}
      {:error, message} -> {:error, message}
    end
  end

  defp check_header(header) do
    cond do
      "WEIGHT" not in header -> {:error, "Falta a coluna WEIGHT."}
      "DATETIME" in header or ("DATE" in header and "TIME" in header) -> :ok
      true -> {:error, "Faltam as colunas DATE e TIME."}
    end
  end

  defp parse_lines(header, lines) do
    lines
    |> Enum.with_index(2)
    |> Enum.reduce_while({:ok, []}, fn {cells, number}, {:ok, acc} ->
      case parse_line(Map.new(Enum.zip(header, cells))) do
        {:ok, measurement} -> {:cont, {:ok, [measurement | acc]}}
        {:error, reason} -> {:halt, {:error, "Linha #{number}: #{reason}."}}
      end
    end)
  end

  defp parse_line(line) do
    with {:ok, measured_at} <- parse_datetime(line),
         {:ok, values} <- parse_values(line),
         true <- Map.has_key?(values, :weight) || {:error, "sem peso"} do
      source = if line["SOURCE"] in [nil, ""], do: "CSV", else: line["SOURCE"]
      {:ok, Map.merge(values, %{measured_at: measured_at, source: source})}
    end
  end

  defp parse_datetime(line) do
    {date, time} =
      case line do
        %{"DATETIME" => value} ->
          case String.split(value, [" ", "T"], parts: 2) do
            [date, time] -> {date, time}
            _ -> {value, ""}
          end

        _ ->
          {line["DATE"], line["TIME"]}
      end

    with {:ok, date} <- Date.from_iso8601(to_string(date)),
         [hour, minute | _] <- String.split(to_string(time), ":"),
         {hour, ""} <- Integer.parse(hour),
         {minute, ""} <- Integer.parse(minute),
         {:ok, time} <- Time.new(hour, minute, 0) do
      {:ok, date |> DateTime.new!(time) |> DateTime.add(@utc_offset_hours, :hour)}
    else
      _ -> {:error, "data ou hora inválida"}
    end
  end

  defp parse_values(line) do
    Enum.reduce_while(@columns, {:ok, %{}}, fn {column, key}, {:ok, acc} ->
      case String.trim(line[column] || "") do
        "" ->
          {:cont, {:ok, acc}}

        text ->
          case Float.parse(text) do
            {value, ""} when value >= 0 -> {:cont, {:ok, Map.put(acc, key, value)}}
            _ -> {:halt, {:error, "valor inválido em #{column}"}}
          end
      end
    end)
  end

  # CSV com aspas (o comentário do openScale pode ter vírgula e quebra de linha).
  defp rows(content), do: rows(content, "", [], [], false)

  defp rows("", field, row, acc, _quoted?) do
    acc = if field == "" and row == [], do: acc, else: [Enum.reverse([field | row]) | acc]
    Enum.reverse(acc)
  end

  defp rows(<<?", ?", rest::binary>>, field, row, acc, true),
    do: rows(rest, field <> "\"", row, acc, true)

  defp rows(<<?", rest::binary>>, field, row, acc, quoted?),
    do: rows(rest, field, row, acc, not quoted?)

  defp rows(<<?,, rest::binary>>, field, row, acc, false),
    do: rows(rest, "", [field | row], acc, false)

  defp rows(<<?\r, ?\n, rest::binary>>, field, row, acc, false),
    do: rows(<<?\n, rest::binary>>, field, row, acc, false)

  defp rows(<<?\n, rest::binary>>, "", [], acc, false), do: rows(rest, "", [], acc, false)

  defp rows(<<?\n, rest::binary>>, field, row, acc, false),
    do: rows(rest, "", [], [Enum.reverse([field | row]) | acc], false)

  defp rows(<<byte, rest::binary>>, field, row, acc, quoted?),
    do: rows(rest, <<field::binary, byte>>, row, acc, quoted?)
end
