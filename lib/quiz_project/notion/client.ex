defmodule QuizProject.Notion.Client do
  @moduledoc """
  Chamadas autenticadas à API do Notion (v1). Recebe sempre um access token
  já válido — tokens de integração pública do Notion não expiram, então,
  diferente de `QuizProject.GoogleCalendar.Client`, não há uma etapa de
  renovação antes de cada chamada.

  Primitivas de leitura e escrita, para servir de base tanto à exportação de
  conteúdo quanto a uma eventual importação futura.
  """

  require Logger

  @base_url "https://api.notion.com/v1"
  @notion_version "2022-06-28"

  @doc "Cria uma página como subpágina de `parent_page_id`."
  def create_page(access_token, parent_page_id, title) do
    body = %{
      parent: %{page_id: parent_page_id},
      properties: %{
        title: %{title: [%{type: "text", text: %{content: title}}]}
      }
    }

    post("#{@base_url}/pages", access_token, body)
  end

  @doc "Acrescenta blocos filhos a um bloco/página existente (até 100 por chamada, limite da API)."
  def append_block_children(access_token, block_id, children) do
    url = "#{@base_url}/blocks/#{block_id}/children"
    request(:patch, url, access_token, %{children: children})
  end

  @doc "Lê uma página — usado para validar acesso ao configurar `parent_page_id`."
  def retrieve_page(access_token, page_id) do
    get("#{@base_url}/pages/#{page_id}", access_token)
  end

  @doc "Lê os blocos filhos de um bloco/página, paginando com `start_cursor` quando necessário."
  def retrieve_block_children(access_token, block_id, start_cursor \\ nil) do
    query = if start_cursor, do: "?" <> URI.encode_query(%{start_cursor: start_cursor}), else: ""
    get("#{@base_url}/blocks/#{block_id}/children" <> query, access_token)
  end

  @doc "Busca páginas/databases acessíveis ao bot."
  def search(access_token, query_text \\ "") do
    post("#{@base_url}/search", access_token, %{query: query_text})
  end

  defp get(url, access_token), do: request(:get, url, access_token, nil)
  defp post(url, access_token, json), do: request(:post, url, access_token, json)

  defp request(method, url, access_token, json) do
    opts =
      [
        method: method,
        url: url,
        headers: [
          {"authorization", "Bearer #{access_token}"},
          {"Notion-Version", @notion_version}
        ]
      ]
      |> maybe_put_json(json)
      |> Keyword.put(:receive_timeout, 10_000)
      |> Kernel.++(Application.get_env(:quiz_project, :notion_req_options, []))

    case Req.request(Req.new(opts)) do
      {:ok, %Req.Response{status: status, body: body}} when status in 200..299 ->
        {:ok, body}

      {:ok, %Req.Response{status: status, body: body}} ->
        Logger.error("[Notion.Client] Erro HTTP #{status} do Notion: #{inspect(body)}")
        {:error, {:http_error, status, body}}

      {:error, reason} ->
        Logger.error("[Notion.Client] Erro de conexão com o Notion: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp maybe_put_json(opts, nil), do: opts
  defp maybe_put_json(opts, json), do: Keyword.put(opts, :json, json)
end
