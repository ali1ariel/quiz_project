defmodule QuizProject.Plans.Duration do
  @moduledoc "Conversão entre milissegundos e o texto digitado/exibido (`40`, `1:30`, `1:05:00`)."

  @doc """
  Interpreta `"40"` (segundos), `"1:30"` (m:ss) ou `"1:05:00"` (h:mm:ss).
  Devolve `{:ok, ms}` ou `:error`.
  """
  def parse(text) when is_binary(text) do
    parts = text |> String.trim() |> String.split(":")

    with true <- length(parts) in 1..3,
         {:ok, nums} <- to_ints(parts),
         true <- tail_in_range?(nums) do
      seconds =
        case nums do
          [s] -> s
          [m, s] -> m * 60 + s
          [h, m, s] -> h * 3600 + m * 60 + s
        end

      {:ok, seconds * 1000}
    else
      _ -> :error
    end
  end

  def parse(_), do: :error

  defp to_ints(parts) do
    Enum.reduce_while(parts, {:ok, []}, fn part, {:ok, acc} ->
      case Integer.parse(part) do
        {n, ""} when n >= 0 -> {:cont, {:ok, acc ++ [n]}}
        _ -> {:halt, :error}
      end
    end)
  end

  defp tail_in_range?([_]), do: true
  defp tail_in_range?([_ | rest]), do: Enum.all?(rest, &(&1 < 60))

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
