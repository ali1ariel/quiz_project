defmodule QuizProject.BodyMetrics.HealthRecord do
  @moduledoc """
  Registro bruto do Samsung Health, como o app Quizzes Health envia. Usuário,
  `type` e `uid` identificam o registro; `offset` é o fuso em que foi medido e
  `data` varia conforme o `type`.
  """
  use Ash.Resource,
    domain: QuizProject.BodyMetrics,
    data_layer: AshPostgres.DataLayer

  @types ~w(sleep exercise heart_rate energy_score skin_temperature)

  postgres do
    table "health_records"
    repo QuizProject.Repo

    references do
      reference :user, on_delete: :delete, on_update: :update
    end
  end

  actions do
    defaults [:read, :destroy]

    create :upsert do
      accept [:user_id, :type, :uid, :start_at, :end_at, :offset, :data]
      upsert? true
      upsert_identity :user_type_uid
      upsert_fields [:start_at, :end_at, :offset, :data, :updated_at]
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :user_id, :uuid, allow_nil?: false

    attribute :type, :string do
      allow_nil? false
      constraints match: ~r/\A(#{Enum.join(@types, "|")})\z/
    end

    attribute :uid, :string, allow_nil?: false
    attribute :start_at, :utc_datetime_usec, allow_nil?: false
    attribute :end_at, :utc_datetime_usec
    attribute :offset, :string
    attribute :data, :map, allow_nil?: false

    timestamps()
  end

  relationships do
    belongs_to :user, QuizProject.Accounts.User do
      allow_nil? false
    end
  end

  identities do
    identity :user_type_uid, [:user_id, :type, :uid]
  end

  def types, do: @types
end
