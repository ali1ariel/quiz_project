defmodule QuizProject.OAuth.RefreshToken do
  @moduledoc "Refresh token rotativo, guardado apenas como hash."

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  schema "oauth_refresh_tokens" do
    field :token_hash, :string
    field :scopes, {:array, :string}
    field :expires_at, :utc_datetime_usec
    field :used_at, :utc_datetime_usec
    field :client_id, :binary_id
    field :user_id, :binary_id
    field :api_token_id, :binary_id

    timestamps(updated_at: false)
  end
end
