defmodule QuizProjectWeb.NotionAuthController do
  use QuizProjectWeb, :controller

  alias QuizProject.Notion

  require Logger

  @doc "Inicia o fluxo OAuth: guarda um `state` anti-CSRF na sessão e redireciona pro Notion."
  def connect(conn, _params) do
    state = :crypto.strong_rand_bytes(32) |> Base.url_encode64()

    conn
    |> put_session(:notion_oauth_state, state)
    |> redirect(external: Notion.authorize_url(state))
  end

  def callback(conn, %{"error" => error}) do
    Logger.warning("[NotionAuthController] Consentimento negado pelo usuário: #{error}")

    conn
    |> put_flash(:error, "Conexão com o Notion cancelada.")
    |> redirect(to: ~p"/settings?tab=notion")
  end

  def callback(conn, %{"state" => state, "code" => code}) do
    expected_state = get_session(conn, :notion_oauth_state)
    conn = delete_session(conn, :notion_oauth_state)

    if valid_state?(state, expected_state) do
      case Notion.connect(conn.assigns.current_user, code) do
        {:ok, _connection} ->
          conn
          |> put_flash(:info, "Notion conectado com sucesso.")
          |> redirect(to: ~p"/settings?tab=notion")

        {:error, error} ->
          Logger.error("[NotionAuthController] Falha ao conectar Notion: #{inspect(error)}")

          conn
          |> put_flash(:error, humanize_error(error))
          |> redirect(to: ~p"/settings?tab=notion")
      end
    else
      conn
      |> put_flash(:error, "Não foi possível confirmar a conexão com o Notion. Tente de novo.")
      |> redirect(to: ~p"/settings?tab=notion")
    end
  end

  def callback(conn, _params) do
    conn
    |> put_flash(:error, "Resposta inesperada do Notion.")
    |> redirect(to: ~p"/settings?tab=notion")
  end

  defp valid_state?(state, expected_state) do
    is_binary(state) and is_binary(expected_state) and
      Plug.Crypto.secure_compare(state, expected_state)
  end

  defp humanize_error({:http_error, _status, _body}),
    do: "O Notion recusou a solicitação. Tente conectar de novo."

  defp humanize_error(%Ash.Error.Invalid{}),
    do: "Não foi possível salvar a conexão. Tente conectar de novo."

  defp humanize_error(_error), do: "Não foi possível conectar ao Notion agora."
end
