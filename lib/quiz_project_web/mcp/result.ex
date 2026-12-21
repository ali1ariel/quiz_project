defmodule QuizProjectWeb.Mcp.Result do
  @moduledoc """
  Formato de resposta de `tools/call`, compartilhado pelas ferramentas MCP:
  sucesso com `structuredContent` e erros de domínio com `isError: true`.
  Espelha o mapeamento de erros de `QuizProjectWeb.Api.Response`.
  """

  def ok(data) do
    %{
      content: [%{type: "text", text: Jason.encode!(data)}],
      structuredContent: data,
      isError: false
    }
  end

  def tool_error(error) do
    %{
      content: [%{type: "text", text: Jason.encode!(%{error: error})}],
      structuredContent: %{error: error},
      isError: true
    }
  end

  def validation(details), do: tool_error(%{code: "validation_error", details: details})

  def conflict(code) do
    tool_error(%{code: code, message: "A operação não é permitida no estado atual"})
  end

  def domain_error(error) when error in [:unauthorized, :not_found, :question_not_found] do
    tool_error(%{code: "not_found", message: "Recurso não encontrado"})
  end

  def domain_error(:not_draft), do: conflict("version_not_editable")
  def domain_error(:no_version), do: conflict("published_version_required")

  def domain_error(%Ash.Error.Invalid{} = error) do
    error.errors
    |> Enum.map(fn
      %{message: message} when is_binary(message) -> message
      other -> Exception.message(other)
    end)
    |> Enum.uniq()
    |> validation()
  end

  def domain_error(error) when is_binary(error), do: validation([error])
  def domain_error(errors) when is_list(errors), do: validation(errors)

  def domain_error(_error) do
    tool_error(%{code: "operation_failed", message: "Não foi possível concluir a operação"})
  end

  @doc "ISO 8601 de um `DateTime`, ou `nil`."
  def datetime(nil), do: nil
  def datetime(%DateTime{} = value), do: DateTime.to_iso8601(value)
end
