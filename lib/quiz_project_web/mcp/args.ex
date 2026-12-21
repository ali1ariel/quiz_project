defmodule QuizProjectWeb.Mcp.Args do
  @moduledoc """
  Leitura de argumentos de ferramentas MCP. Os erros voltam como lista de
  mensagens, o formato que `QuizProjectWeb.Mcp.Result.domain_error/1` espera.
  """

  @bad_date "data inválida, use YYYY-MM-DD"

  @doc "Data ISO 8601; ausente ou vazia vira `default`."
  def date(nil, default), do: {:ok, default}
  def date("", default), do: {:ok, default}

  def date(value, _default) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> {:ok, date}
      _ -> {:error, [@bad_date]}
    end
  end

  def date(_value, _default), do: {:error, [@bad_date]}

  @doc "Data obrigatória, sem valor padrão."
  def required_date(value) when is_binary(value) and value != "", do: date(value, nil)
  def required_date(_value), do: {:error, [@bad_date]}
end
