defmodule QuizProjectWeb.OAuthController do
  @moduledoc """
  Endpoints OAuth 2.1: registro dinâmico, authorize (navegador), token e revoke.

  `authorize` roda no pipeline `:browser` com login obrigatório; o resto é
  máquina-a-máquina, sem sessão.
  """

  use QuizProjectWeb, :controller

  alias QuizProject.OAuth

  @authorize_fields ~w(response_type client_id redirect_uri code_challenge code_challenge_method state scope)

  ## POST /oauth/register

  def register(conn, params) do
    case OAuth.register_client(params) do
      {:ok, client} ->
        conn
        |> put_status(:created)
        |> json(%{
          client_id: client.id,
          client_name: client.client_name,
          redirect_uris: client.redirect_uris,
          grant_types: ["authorization_code", "refresh_token"],
          response_types: ["code"],
          token_endpoint_auth_method: "none"
        })

      {:error, :invalid_redirect_uri} ->
        oauth_error(
          conn,
          :bad_request,
          "invalid_redirect_uri",
          "redirect_uris deve listar de 1 a 10 URIs https (ou http em localhost)."
        )

      {:error, _reason} ->
        oauth_error(conn, :bad_request, "invalid_client_metadata", "Não foi possível registrar.")
    end
  end

  ## GET /oauth/authorize

  def authorize(conn, params) do
    case OAuth.validate_authorization_request(params) do
      {:ok, request} ->
        render(conn, :consent,
          request: request,
          fields: Map.take(params, @authorize_fields),
          page_title: "Autorizar acesso - Quizzes"
        )

      {:error, {:redirect, uri, state, error, description}} ->
        redirect_with(conn, uri, error: error, error_description: description, state: state)

      {:error, reason} ->
        render_request_error(conn, reason)
    end
  end

  ## POST /oauth/authorize

  def decide(conn, params) do
    case OAuth.validate_authorization_request(params) do
      {:ok, request} ->
        if params["decision"] == "approve" do
          code = OAuth.create_authorization_code(conn.assigns.current_user, request)
          redirect_with(conn, request.redirect_uri, code: code, state: request.state)
        else
          redirect_with(conn, request.redirect_uri,
            error: "access_denied",
            error_description: "O usuário negou o acesso.",
            state: request.state
          )
        end

      {:error, {:redirect, uri, state, error, description}} ->
        redirect_with(conn, uri, error: error, error_description: description, state: state)

      {:error, reason} ->
        render_request_error(conn, reason)
    end
  end

  ## POST /oauth/token

  def token(conn, %{"grant_type" => "authorization_code"} = params) do
    respond_token(conn, OAuth.exchange_code(params))
  end

  def token(conn, %{"grant_type" => "refresh_token"} = params) do
    respond_token(conn, OAuth.refresh(params))
  end

  def token(conn, _params) do
    oauth_error(
      conn,
      :bad_request,
      "unsupported_grant_type",
      "Use authorization_code ou refresh_token."
    )
  end

  defp respond_token(conn, {:ok, body}) do
    conn
    |> no_store()
    |> json(body)
  end

  defp respond_token(conn, {:error, :invalid_request}) do
    oauth_error(conn, :bad_request, "invalid_request", "Parâmetros obrigatórios ausentes.")
  end

  defp respond_token(conn, {:error, _reason}) do
    oauth_error(conn, :bad_request, "invalid_grant", "Código ou refresh token inválido ou expirado.")
  end

  ## POST /oauth/revoke

  def revoke(conn, params) do
    :ok = OAuth.revoke(params["token"])

    conn
    |> no_store()
    |> json(%{})
  end

  ## Helpers

  defp render_request_error(conn, reason) do
    message =
      case reason do
        :invalid_client -> "Aplicativo desconhecido. Registre o cliente novamente."
        :invalid_redirect_uri -> "O endereço de retorno não está registrado para este aplicativo."
      end

    conn
    |> put_status(:bad_request)
    |> render(:request_error, message: message, page_title: "Pedido inválido - Quizzes")
  end

  defp oauth_error(conn, status, error, description) do
    conn
    |> no_store()
    |> put_status(status)
    |> json(%{error: error, error_description: description})
  end

  defp no_store(conn) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("pragma", "no-cache")
  end

  # `redirect_uri` já foi conferido contra os URIs registrados do cliente.
  defp redirect_with(conn, uri, query) do
    parsed = URI.parse(uri)
    extra = query |> Enum.reject(fn {_key, value} -> is_nil(value) end) |> URI.encode_query()
    merged = if parsed.query, do: parsed.query <> "&" <> extra, else: extra

    redirect(conn, external: URI.to_string(%{parsed | query: merged}))
  end
end
