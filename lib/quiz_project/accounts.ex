defmodule QuizProject.Accounts do
  use Ash.Domain

  require Ash.Query

  alias QuizProject.Accounts.{ApiToken, GoogleCalendarConnection, NotionConnection}

  @api_scopes ["quizzes:read", "quizzes:write", "quizzes:publish", "study:write", "store:write"]

  resources do
    resource QuizProject.Accounts.User do
      define :register_user, action: :register
      define :get_user_by_id, action: :read, get_by: [:id]
    end

    resource ApiToken
    resource GoogleCalendarConnection
    resource NotionConnection
  end

  @doc "Emite um token de API. O valor puro é retornado somente nesta chamada."
  def issue_api_token(%{id: user_id}, attrs \\ %{}) do
    token = "quiz_" <> (:crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false))

    token_attrs = %{
      user_id: user_id,
      name: Map.get(attrs, :name, "Integração API"),
      token_hash: hash_token(token),
      scopes: @api_scopes,
      expires_at: Map.get(attrs, :expires_at)
    }

    case ApiToken
         |> Ash.Changeset.for_create(:create, token_attrs, authorize?: false)
         |> Ash.create() do
      {:ok, record} -> {:ok, token, record}
      {:error, error} -> {:error, error}
    end
  end

  @doc "Autentica um token Bearer e retorna seu usuário e registro."
  def authenticate_api_token("quiz_" <> _ = token) do
    result =
      ApiToken
      |> Ash.Query.filter(token_hash == ^hash_token(token))
      |> Ash.Query.load(:user)
      |> Ash.read_one(authorize?: false)

    case result do
      {:ok, %ApiToken{} = record} ->
        if expired?(record) do
          :error
        else
          _ = record |> Ash.Changeset.for_update(:touch, %{}, authorize?: false) |> Ash.update()
          {:ok, record.user, record}
        end

      _ ->
        :error
    end
  end

  def authenticate_api_token(_token), do: :error

  @doc "Revoga o token autenticado."
  def revoke_api_token(%ApiToken{user_id: user_id} = token, %{id: user_id}) do
    Ash.destroy(token, authorize?: false)
  end

  def revoke_api_token(token_id, %{id: user_id}) when is_binary(token_id) do
    case Ash.get(ApiToken, token_id, authorize?: false) do
      {:ok, %ApiToken{user_id: ^user_id} = token} ->
        case Ash.destroy(token, authorize?: false) do
          :ok -> {:ok, token}
          {:ok, _destroyed} -> {:ok, token}
          {:error, error} -> {:error, error}
        end

      _ ->
        {:error, :not_found}
    end
  end

  def revoke_api_token(_token, _user), do: {:error, :unauthorized}

  @doc "Lista os tokens de API do usuário, sem expor os hashes."
  def list_api_tokens(%{id: user_id}) do
    ApiToken
    |> Ash.Query.filter(user_id == ^user_id)
    |> Ash.Query.sort(inserted_at: :desc)
    |> Ash.read!(authorize?: false)
  end

  @doc "Atualiza nome e e-mail do usuário."
  def update_profile(user, attrs) do
    user
    |> Ash.Changeset.for_update(:update_profile, attrs, authorize?: false)
    |> Ash.update()
  end

  @doc "Troca a senha após validar a senha atual."
  def change_password(user, current_password, new_password) do
    user
    |> Ash.Changeset.for_update(
      :change_password,
      %{current_password: current_password, password: new_password},
      authorize?: false
    )
    |> Ash.update()
  end

  @doc "Busca a conexão do Google Calendar do usuário, se existir."
  def get_google_calendar_connection(%{id: user_id}) do
    GoogleCalendarConnection
    |> Ash.Query.filter(user_id == ^user_id)
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, nil} -> {:error, :not_found}
      {:ok, connection} -> {:ok, connection}
      {:error, error} -> {:error, error}
    end
  end

  @doc "Busca a conexão pelo id do canal de push notifications (lookup do webhook, sem actor)."
  def get_google_calendar_connection_by_channel_id(channel_id) do
    GoogleCalendarConnection
    |> Ash.Query.filter(channel_id == ^channel_id)
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, nil} -> {:error, :not_found}
      {:ok, connection} -> {:ok, connection}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  Conexões cujo canal de push notifications está sem registro ainda ou vai
  expirar até `before` — usado por `GoogleCalendar.WatchRenewer` pra saber
  o que renovar.
  """
  def list_google_calendar_connections_needing_watch_renewal(before) do
    GoogleCalendarConnection
    |> Ash.Query.filter(is_nil(channel_expires_at) or channel_expires_at <= ^before)
    |> Ash.read!(authorize?: false)
  end

  @doc "Cria (ou recria) a conexão do usuário com o Google Calendar."
  def upsert_google_calendar_connection(%{id: user_id}, attrs) do
    case get_google_calendar_connection(%{id: user_id}) do
      {:ok, existing} -> Ash.destroy(existing, authorize?: false)
      {:error, :not_found} -> :ok
    end

    GoogleCalendarConnection
    |> Ash.Changeset.for_create(:create, Map.put(attrs, :user_id, user_id), authorize?: false)
    |> Ash.create()
  end

  @doc "Atualiza o access token (e opcionalmente o refresh token) após troca/renovação."
  def update_google_calendar_tokens(%GoogleCalendarConnection{} = connection, attrs) do
    connection
    |> Ash.Changeset.for_update(:update_tokens, attrs, authorize?: false)
    |> Ash.update()
  end

  @doc "Atualiza o estado do canal de push notifications (`events.watch`)."
  def update_google_calendar_watch_channel(%GoogleCalendarConnection{} = connection, attrs) do
    connection
    |> Ash.Changeset.for_update(:update_watch_channel, attrs, authorize?: false)
    |> Ash.update()
  end

  @doc "Atualiza o cursor de sincronização incremental após uma reconciliação bem-sucedida."
  def update_google_calendar_sync_state(%GoogleCalendarConnection{} = connection, sync_token) do
    connection
    |> Ash.Changeset.for_update(:update_sync_state, %{sync_token: sync_token}, authorize?: false)
    |> Ash.update()
  end

  @doc "Registra o último erro de sincronização, para exibir em Settings."
  def record_google_calendar_sync_error(%GoogleCalendarConnection{} = connection, error) do
    connection
    |> Ash.Changeset.for_update(:record_sync_error, %{error: error}, authorize?: false)
    |> Ash.update()
  end

  @doc "Desconecta o usuário do Google Calendar (mantém calendário e eventos do lado do Google)."
  def disconnect_google_calendar(%GoogleCalendarConnection{user_id: user_id} = connection, %{
        id: user_id
      }) do
    case Ash.destroy(connection, authorize?: false) do
      :ok -> {:ok, connection}
      {:ok, _destroyed} -> {:ok, connection}
      {:error, error} -> {:error, error}
    end
  end

  def disconnect_google_calendar(_connection, _user), do: {:error, :unauthorized}

  @doc "Busca a conexão do Notion do usuário, se existir."
  def get_notion_connection(%{id: user_id}) do
    NotionConnection
    |> Ash.Query.filter(user_id == ^user_id)
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, nil} -> {:error, :not_found}
      {:ok, connection} -> {:ok, connection}
      {:error, error} -> {:error, error}
    end
  end

  @doc "Cria (ou recria) a conexão do usuário com o Notion."
  def upsert_notion_connection(%{id: user_id}, attrs) do
    case get_notion_connection(%{id: user_id}) do
      {:ok, existing} -> Ash.destroy(existing, authorize?: false)
      {:error, :not_found} -> :ok
    end

    NotionConnection
    |> Ash.Changeset.for_create(:create, Map.put(attrs, :user_id, user_id), authorize?: false)
    |> Ash.create()
  end

  @doc "Define/atualiza a página-pai sob a qual futuras exportações criarão subpáginas."
  def update_notion_parent_page(%NotionConnection{} = connection, parent_page_id) do
    connection
    |> Ash.Changeset.for_update(:update_parent_page, %{parent_page_id: parent_page_id},
      authorize?: false
    )
    |> Ash.update()
  end

  @doc "Registra que a conexão/página-pai foi validada com sucesso contra a API do Notion."
  def record_notion_sync_success(%NotionConnection{} = connection) do
    connection
    |> Ash.Changeset.for_update(:record_sync_success, %{}, authorize?: false)
    |> Ash.update()
  end

  @doc "Registra o último erro de validação/sincronização com o Notion, para exibir em Settings."
  def record_notion_sync_error(%NotionConnection{} = connection, error) do
    connection
    |> Ash.Changeset.for_update(:record_sync_error, %{error: error}, authorize?: false)
    |> Ash.update()
  end

  @doc "Desconecta o usuário do Notion (apaga só a conexão local)."
  def disconnect_notion_connection(%NotionConnection{user_id: user_id} = connection, %{
        id: user_id
      }) do
    case Ash.destroy(connection, authorize?: false) do
      :ok -> {:ok, connection}
      {:ok, _destroyed} -> {:ok, connection}
      {:error, error} -> {:error, error}
    end
  end

  def disconnect_notion_connection(_connection, _user), do: {:error, :unauthorized}

  defp hash_token(token) do
    :crypto.hash(:sha256, token)
    |> Base.encode16(case: :lower)
  end

  defp expired?(%ApiToken{expires_at: nil}), do: false

  defp expired?(%ApiToken{expires_at: expires_at}) do
    DateTime.compare(expires_at, DateTime.utc_now()) != :gt
  end
end
