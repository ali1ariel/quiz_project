defmodule QuizProject.Notion.OAuth do
  @moduledoc """
  Autenticação OAuth2 com o Notion: URL de consentimento e troca de código
  por token. Cliente HTTP é sempre `Req`, seguindo o padrão dos outros
  providers externos (ver `QuizProject.GoogleCalendar.OAuth`).

  Diferente do Google, o Notion não expira o access token de uma integração
  pública e não devolve `refresh_token` — por isso não há aqui nada
  equivalente a `refresh_access_token/1`/`get_valid_access_token/1`. Também
  não há endpoint de revogação documentado: desconectar (`QuizProject.Notion.disconnect/1`)
  só apaga a conexão local.
  """

  require Logger

  @notion_version "2022-06-28"
  @authorize_url "https://api.notion.com/v1/oauth/authorize"
  @token_url "https://api.notion.com/v1/oauth/token"

  @doc "Monta a URL de consentimento do Notion para o usuário conectar seu workspace."
  def authorize_url(state) do
    query =
      URI.encode_query(%{
        client_id: client_id(),
        redirect_uri: redirect_uri(),
        response_type: "code",
        owner: "user",
        state: state
      })

    @authorize_url <> "?" <> query
  end

  @doc "Troca o código de autorização por um access token (sem refresh — Notion não expira)."
  def exchange_code(code) do
    request =
      Req.new(
        [
          url: @token_url,
          method: :post,
          headers: [
            {"authorization", "Basic " <> basic_auth()},
            {"Notion-Version", @notion_version}
          ],
          json: %{grant_type: "authorization_code", code: code, redirect_uri: redirect_uri()},
          receive_timeout: 10_000
        ] ++ Application.get_env(:quiz_project, :notion_req_options, [])
      )

    case Req.request(request) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, token_data(body)}

      {:ok, %Req.Response{status: status, body: body}} ->
        Logger.error("[Notion.OAuth] Erro HTTP #{status} do Notion: #{inspect(body)}")
        {:error, {:http_error, status, body}}

      {:error, reason} ->
        Logger.error("[Notion.OAuth] Erro de conexão com o Notion: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp token_data(body) do
    %{
      access_token: Map.fetch!(body, "access_token"),
      bot_id: Map.get(body, "bot_id"),
      workspace_name: Map.get(body, "workspace_name"),
      workspace_icon: Map.get(body, "workspace_icon"),
      workspace_id: Map.get(body, "workspace_id")
    }
  end

  defp basic_auth, do: Base.encode64("#{client_id()}:#{client_secret()}")

  defp client_id, do: Application.fetch_env!(:quiz_project, :notion_client_id)
  defp client_secret, do: Application.fetch_env!(:quiz_project, :notion_client_secret)
  defp redirect_uri, do: Application.fetch_env!(:quiz_project, :notion_oauth_redirect_uri)
end
