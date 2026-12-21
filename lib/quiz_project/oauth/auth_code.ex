defmodule QuizProject.OAuth.AuthCode do
  @moduledoc "Authorization code de uso único, guardado apenas como hash."

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  schema "oauth_codes" do
    field :code_hash, :string
    field :redirect_uri, :string
    field :code_challenge, :string
    field :scopes, {:array, :string}
    field :expires_at, :utc_datetime_usec
    field :client_id, :binary_id
    field :user_id, :binary_id

    timestamps(updated_at: false)
  end
end
