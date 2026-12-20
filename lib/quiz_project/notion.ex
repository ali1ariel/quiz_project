defmodule QuizProject.Notion do
  @moduledoc """
  Conexão de cada usuário com seu próprio workspace Notion: OAuth2 e a
  página-pai escolhida por ele, sob a qual futuras exportações de conteúdo
  criarão subpáginas. Este módulo orquestra `Notion.OAuth` (autenticação) e
  `Notion.Client` (chamadas à API), persistindo o estado via
  `QuizProject.Accounts` — do mesmo jeito que `QuizProject.GoogleCalendar`
  já faz para o Google Calendar.

  Nenhuma exportação de conteúdo (`StudyMaterial` ou qualquer outro
  domínio) é feita por este módulo ainda — é só o esqueleto de conexão.
  """

  alias QuizProject.Accounts
  alias QuizProject.Notion.{Client, OAuth}

  @doc "URL de consentimento do Notion para iniciar a conexão."
  defdelegate authorize_url(state), to: OAuth

  @doc """
  Troca o código de autorização por um token e grava a conexão do usuário —
  substituindo uma conexão anterior, se existir (reconexão).
  """
  def connect(user, code) do
    with {:ok, token_data} <- OAuth.exchange_code(code) do
      Accounts.upsert_notion_connection(user, %{
        access_token: token_data.access_token,
        bot_id: token_data.bot_id,
        workspace_name: token_data.workspace_name,
        workspace_icon: token_data.workspace_icon,
        workspace_id: token_data.workspace_id
      })
    end
  end

  @doc "Desconecta o usuário do Notion — apaga só a conexão local (Notion não expõe revogação)."
  def disconnect(user) do
    with {:ok, connection} <- Accounts.get_notion_connection(user) do
      Accounts.disconnect_notion_connection(connection, user)
    end
  end

  @doc """
  Define/atualiza a página-pai do usuário, validando com `Client.retrieve_page/2`
  antes de salvar — garante que o bot realmente tem acesso à página colada.
  Aceita tanto o ID puro quanto a URL completa da página do Notion.
  """
  def set_parent_page(user, raw_page_id_or_url) do
    with {:ok, connection} <- Accounts.get_notion_connection(user),
         {:ok, page_id} <- normalize_page_id(raw_page_id_or_url),
         {:ok, _page} <- Client.retrieve_page(connection.access_token, page_id) do
      Accounts.record_notion_sync_success(connection)
      Accounts.update_notion_parent_page(connection, page_id)
    else
      {:error, :not_found} ->
        {:error, :not_connected}

      {:error, :invalid_page_id} = error ->
        error

      {:error, reason} ->
        case Accounts.get_notion_connection(user) do
          {:ok, connection} -> Accounts.record_notion_sync_error(connection, inspect(reason))
          {:error, :not_found} -> :ok
        end

        {:error, :page_not_accessible}
    end
  end

  # IDs de página do Notion são 32 caracteres hexadecimais — a URL colada
  # traz esses 32 caracteres soltos no final do path, sem hífen; o ID "puro"
  # pode vir com ou sem hífen. Normaliza pro formato UUID (com hífen), que a
  # API aceita de forma consistente.
  defp normalize_page_id(raw) when is_binary(raw) do
    hex = raw |> String.replace("-", "") |> then(&Regex.run(~r/[0-9a-fA-F]{32}$/, &1))

    case hex do
      [match] ->
        <<a::binary-8, b::binary-4, c::binary-4, d::binary-4, e::binary-12>> = match
        {:ok, "#{a}-#{b}-#{c}-#{d}-#{e}"}

      nil ->
        {:error, :invalid_page_id}
    end
  end

  defp normalize_page_id(_), do: {:error, :invalid_page_id}
end
