defmodule QuizProjectWeb.BodyMetricsLive.DayFormat do
  @moduledoc "Textos e cores das telas do relógio."

  alias QuizProjectWeb.BodyMetricsLive.Data

  @weekdays ~w(seg ter qua qui sex sáb dom)
  @months ~w(janeiro fevereiro março abril maio junho julho agosto setembro outubro novembro dezembro)

  def weekday(date), do: Enum.at(@weekdays, Date.day_of_week(date) - 1)
  def month_name(date), do: Enum.at(@months, date.month - 1)

  def day_label(date, today) do
    prefix =
      case Date.diff(today, date) do
        0 -> "Hoje"
        1 -> "Ontem"
        _ -> weekday(date)
      end

    year = if date.year == today.year, do: "", else: " de #{date.year}"
    "#{prefix}, #{date.day} de #{month_name(date)}#{year}"
  end

  def clock(%NaiveDateTime{} = at), do: Calendar.strftime(at, "%H:%M")

  @doc "Minutos como \"7h 30min\"."
  def duration(minutes) do
    case round(minutes) do
      total when total < 60 -> "#{total}min"
      total -> "#{div(total, 60)}h #{pad(rem(total, 60))}min"
    end
  end

  def short_duration(minutes), do: minutes |> duration() |> String.replace(["min", " "], &short/1)

  defp short("min"), do: "m"
  defp short(" "), do: ""

  defp pad(number), do: number |> Integer.to_string() |> String.pad_leading(2, "0")

  def decimal(value, decimals \\ 1), do: Data.number(value, decimals)

  @doc "Nível da nota de sono ou de energia e a cor dele."
  def grade(score) when score >= 85, do: {"Excelente", "info"}
  def grade(score) when score >= 70, do: {"Bom", "success"}
  def grade(score) when score >= 50, do: {"Regular", "warning"}
  def grade(_score), do: {"Atenção", "error"}

  def grade_text(score) do
    case grade(score) do
      {_, "info"} -> "text-info"
      {_, "success"} -> "text-success"
      {_, "warning"} -> "text-warning"
      {_, "error"} -> "text-error"
    end
  end

  def grade_bg(score) do
    case grade(score) do
      {_, "info"} -> "bg-info"
      {_, "success"} -> "bg-success"
      {_, "warning"} -> "bg-warning"
      {_, "error"} -> "bg-error"
    end
  end

  @doc """
  Variação contra o dia anterior: `%{text, tone}`, ou `nil` sem comparação.
  `better` é `:higher`, `:lower` ou `nil`, quando nenhum lado é melhor.
  """
  def change(value, previous, _better, _format) when is_nil(value) or is_nil(previous), do: nil

  def change(value, previous, better, format) do
    diff = value - previous
    # Sinal e cor saem do texto exibido, para "±0" não parecer mudança.
    text = format.(abs(diff))

    cond do
      text == format.(0) -> %{text: "±" <> text, tone: nil}
      diff > 0 -> %{text: "+" <> text, tone: tone(:higher, better)}
      true -> %{text: "−" <> text, tone: tone(:lower, better)}
    end
  end

  defp tone(_direction, nil), do: nil
  defp tone(direction, direction), do: :better
  defp tone(_direction, _better), do: :worse

  def toned(:better), do: "text-success"
  def toned(:worse), do: "text-error"
  def toned(nil), do: nil

  def whole(value), do: value |> round() |> Integer.to_string()

  def workout_name(%{title: title}) when is_binary(title) and title != "", do: title
  def workout_name(%{type: "walking"}), do: "Caminhada"
  def workout_name(%{type: "running"}), do: "Corrida"
  def workout_name(%{type: "cycling"}), do: "Ciclismo"
  def workout_name(_workout), do: "Outro treino"
end
