defmodule QuizProject.BodyMetrics.FavoritePeriod do
  @moduledoc """
  Intervalo que o usuário guardou para voltar a ele na aba Saúde. Sem `ends_on`,
  vai de `starts_on` até o dia em que for aberto.
  """
  use Ash.Resource,
    domain: QuizProject.BodyMetrics,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "body_favorite_periods"
    repo QuizProject.Repo

    references do
      reference :user, on_delete: :delete, on_update: :update
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      accept [:user_id, :name, :starts_on, :ends_on]
    end

    update :update do
      accept [:name, :starts_on, :ends_on]
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :user_id, :uuid, allow_nil?: false

    attribute :name, :string do
      allow_nil? false
      constraints max_length: 60
    end

    attribute :starts_on, :date, allow_nil?: false
    attribute :ends_on, :date

    timestamps()
  end

  relationships do
    belongs_to :user, QuizProject.Accounts.User do
      allow_nil? false
    end
  end
end
