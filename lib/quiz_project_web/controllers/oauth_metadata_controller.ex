defmodule QuizProjectWeb.OAuthMetadataController do
  @moduledoc "Documentos de descoberta OAuth consumidos por clientes MCP."

  use QuizProjectWeb, :controller

  alias QuizProject.OAuth

  @doc "RFC 9728: diz ao cliente qual servidor de autorização protege o `/api/mcp`."
  def protected_resource(conn, _params) do
    json(conn, %{
      resource: base_url() <> "/api/mcp",
      authorization_servers: [base_url()],
      scopes_supported: OAuth.scopes_supported(),
      bearer_methods_supported: ["header"]
    })
  end

  @doc "RFC 8414: endpoints e capacidades do servidor de autorização."
  def authorization_server(conn, _params) do
    json(conn, %{
      issuer: base_url(),
      authorization_endpoint: base_url() <> "/oauth/authorize",
      token_endpoint: base_url() <> "/oauth/token",
      registration_endpoint: base_url() <> "/oauth/register",
      revocation_endpoint: base_url() <> "/oauth/revoke",
      response_types_supported: ["code"],
      grant_types_supported: ["authorization_code", "refresh_token"],
      code_challenge_methods_supported: ["S256"],
      token_endpoint_auth_methods_supported: ["none"],
      scopes_supported: OAuth.scopes_supported()
    })
  end

  defp base_url, do: QuizProjectWeb.Endpoint.url()
end
