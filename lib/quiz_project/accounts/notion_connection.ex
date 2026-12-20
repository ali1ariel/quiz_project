defmodule QuizProject.Accounts.NotionConnection do
  @moduledoc """
  Conexão de um usuário com o seu workspace Notion: credenciais OAuth e a
  página-pai escolhida por ele, sob a qual futuras exportações criarão
  subpáginas.

  Diferente do Google, o token de uma integração pública do Notion não
  expira e a API não devolve (nem documenta) `refresh_token` — por isso não
  há nada aqui equivalente a `access_token_expires_at`/`update_tokens`.

  Um usuário tem no máximo uma conexão (`identity :unique_user`).
  """

  use Ash.Resource,
    domain: QuizProject.Accounts,
    data_layer: AshPostgres.DataLayer

  alias QuizProject.Accounts.EncryptedString

  postgres do
    table "notion_connections"
    repo QuizProject.Repo

    references do
      reference :user, on_delete: :delete
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      accept [:user_id, :access_token, :bot_id, :workspace_name, :workspace_icon, :workspace_id]
    end

    update :update_parent_page do
      accept []
      require_atomic? false

      argument :parent_page_id, :string, allow_nil?: false

      change set_attribute(:parent_page_id, arg(:parent_page_id))
    end

    update :record_sync_success do
      accept []
      require_atomic? false

      change set_attribute(:last_synced_at, &DateTime.utc_now/0)
      change set_attribute(:last_sync_error, nil)
    end

    update :record_sync_error do
      accept []
      require_atomic? false

      argument :error, :string, allow_nil?: false

      change set_attribute(:last_sync_error, arg(:error))
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :access_token, EncryptedString do
      allow_nil? false
      sensitive? true
    end

    attribute :bot_id, :string
    attribute :workspace_name, :string
    attribute :workspace_icon, :string
    attribute :workspace_id, :string

    # Página sob a qual futuras exportações criam subpáginas — nula até o
    # usuário colar o ID/URL de uma página do seu workspace em Configurações.
    attribute :parent_page_id, :string

    attribute :last_synced_at, :utc_datetime_usec
    attribute :last_sync_error, :string

    timestamps()
  end

  relationships do
    belongs_to :user, QuizProject.Accounts.User do
      allow_nil? false
    end
  end

  identities do
    identity :unique_user, [:user_id]
  end
end
