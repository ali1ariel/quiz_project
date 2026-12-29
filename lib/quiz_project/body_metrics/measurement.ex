defmodule QuizProject.BodyMetrics.Measurement do
  @moduledoc """
  Uma pesagem. `measured_at` é UTC, truncado no minuto, e junto com o usuário
  identifica a medição. Percentuais em %, massas em kg, TMB em kcal. Pesagens
  sem composição (só peso, que às vezes a balança registra) não são aceitas.
  """
  use Ash.Resource,
    domain: QuizProject.BodyMetrics,
    data_layer: AshPostgres.DataLayer

  @metrics ~w(weight bmi body_fat water muscle protein bone visceral_fat bmr metabolic_age
              muscle_mass subcutaneous_fat)a

  postgres do
    table "body_measurements"
    repo QuizProject.Repo

    references do
      reference :user, on_delete: :delete, on_update: :update
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      accept [:user_id, :measured_at, :source | @metrics]
    end

    update :update do
      accept @metrics
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :user_id, :uuid do
      allow_nil? false
    end

    attribute :measured_at, :utc_datetime do
      allow_nil? false
    end

    attribute :source, :string
    attribute :weight, :float, allow_nil?: false

    for name <- @metrics -- [:weight] do
      attribute name, :float
    end

    timestamps()
  end

  relationships do
    belongs_to :user, QuizProject.Accounts.User do
      allow_nil? false
    end
  end

  identities do
    identity :user_measured_at, [:user_id, :measured_at]
  end

  def metrics, do: @metrics

  @composition ~w(body_fat water muscle muscle_mass protein bone visceral_fat)a

  @doc "Há composição corporal, e não só peso (o IMC sai do próprio peso)?"
  def composition?(values), do: Enum.any?(@composition, &is_number(values[&1]))
end
