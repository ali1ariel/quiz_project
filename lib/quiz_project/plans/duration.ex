defmodule QuizProject.Plans.Duration do
  @moduledoc "Conversão entre milissegundos e o texto digitado/exibido (`40`, `1:30`, `1:05:00`)."

  @doc """
  Interpreta o texto do campo de duração. Devolve `{:ok, ms}` ou `:error`.

    * só dígitos: comportamento de input numérico, os dígitos entram da
      direita para a esquerda (`30` = 0:30, `100` = 1:00, `230` = 2:30,
      `10000` = 1:00:00)
    * com dois pontos: `1:30` (m:ss) ou `1:05:00` (h:mm:ss)

  Minutos ou segundos acima de 59 são somados (`90` = 1:30, `1:75` = 2:15).
  """
  def parse(text) when is_binary(text) do
    trimmed = String.trim(text)

    cond do
      Regex.match?(~r/^\d{1,8}$/, trimmed) -> {:ok, positional(trimmed) * 1000}
      String.contains?(trimmed, ":") -> parse_colons(trimmed)
      true -> :error
    end
  end

  def parse(_), do: :error

  defp positional(digits) do
    {head, seconds} = String.split_at(digits, -2)
    {hours, minutes} = String.split_at(head, -2)
    to_int(hours) * 3600 + to_int(minutes) * 60 + to_int(seconds)
  end

  defp to_int(""), do: 0
  defp to_int(text), do: String.to_integer(text)

  defp parse_colons(text) do
    parts = String.split(text, ":")

    with true <- length(parts) in 2..3,
         true <- Enum.all?(parts, &Regex.match?(~r/^\d{1,6}$/, &1)) do
      case Enum.map(parts, &String.to_integer/1) do
        [m, s] -> {:ok, (m * 60 + s) * 1000}
        [h, m, s] -> {:ok, (h * 3600 + m * 60 + s) * 1000}
      end
    else
      _ -> :error
    end
  end

  @doc "Formato de campo e de linha: `00:40`, `02:00`, `1:05:00`."
  def clock(ms) when is_integer(ms) do
    {h, m, s} = split(ms)

    if h > 0,
      do: "#{h}:#{pad(m)}:#{pad(s)}",
      else: "#{pad(m)}:#{pad(s)}"
  end

  @doc "Formato de total: `7:00`, `0:40`, `1:05:00`."
  def short(ms) when is_integer(ms) do
    {h, m, s} = split(ms)

    if h > 0,
      do: "#{h}:#{pad(m)}:#{pad(s)}",
      else: "#{m}:#{pad(s)}"
  end

  defp split(ms) do
    total = div(max(ms, 0), 1000)
    {div(total, 3600), div(rem(total, 3600), 60), rem(total, 60)}
  end

  defp pad(n), do: n |> Integer.to_string() |> String.pad_leading(2, "0")
end
