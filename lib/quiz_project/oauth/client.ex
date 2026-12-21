defmodule QuizProject.OAuth.Client do
  @moduledoc "Cliente OAuth público registrado dinamicamente (RFC 7591)."

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  schema "oauth_clients" do
    field :client_name, :string
    field :redirect_uris, {:array, :string}

    timestamps(updated_at: false)
  end
end
