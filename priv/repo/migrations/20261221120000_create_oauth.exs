defmodule QuizProject.Repo.Migrations.CreateOauth do
  @moduledoc """
  Tabelas do servidor de autorização OAuth 2.1 usado por clientes MCP.

  Fora do Ash de propósito: são registros internos do protocolo, sem action
  nem policy. O access token em si continua sendo um `api_tokens`.
  """

  use Ecto.Migration

  def change do
    create table(:oauth_clients, primary_key: false) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :client_name, :text, null: false
      add :redirect_uris, {:array, :text}, null: false

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
    end

    create table(:oauth_codes, primary_key: false) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :code_hash, :text, null: false
      add :redirect_uri, :text, null: false
      add :code_challenge, :text, null: false
      add :scopes, {:array, :text}, null: false
      add :expires_at, :utc_datetime_usec, null: false

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :client_id, references(:oauth_clients, type: :uuid, on_delete: :delete_all),
        null: false

      add :user_id, references(:users, type: :uuid, on_delete: :delete_all), null: false
    end

    create unique_index(:oauth_codes, [:code_hash])

    create table(:oauth_refresh_tokens, primary_key: false) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :token_hash, :text, null: false
      add :scopes, {:array, :text}, null: false
      add :expires_at, :utc_datetime_usec, null: false

      # Preenchido na rotação. Um refresh token já usado que reaparece indica
      # vazamento: o grant inteiro é revogado.
      add :used_at, :utc_datetime_usec

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :client_id, references(:oauth_clients, type: :uuid, on_delete: :delete_all),
        null: false

      add :user_id, references(:users, type: :uuid, on_delete: :delete_all), null: false

      # Revogar o access token (Configurações → Tokens) leva o refresh junto.
      add :api_token_id, references(:api_tokens, type: :uuid, on_delete: :delete_all),
        null: false
    end

    create unique_index(:oauth_refresh_tokens, [:token_hash])
  end
end
