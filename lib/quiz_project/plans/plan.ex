defmodule QuizProject.Plans.Plan do
  @moduledoc """
  Plano de cronômetros: uma árvore de blocos e cronômetros (ver
  `QuizProject.Plans.Tree`) guardada num único JSONB. `owner_key` é opaco,
  como em `QuizProject.Clocks.Clock`.
  """
  use Ash.Resource,
    domain: QuizProject.Plans,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "plans"
    repo QuizProject.Repo
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      accept [:owner_key, :name, :description, :tree, :sounds]
    end

    update :update do
      accept [:name, :description, :tree, :sounds]
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :owner_key, :string do
      allow_nil? false
      constraints max_length: 255
    end

    attribute :name, :string do
      allow_nil? false
      constraints max_length: 80
    end

    attribute :description, :string do
      constraints max_length: 300
    end

    attribute :tree, {:array, :map} do
      allow_nil? false
      default []
    end

    # Escolhas de som por posição (`QuizProject.Plans.Sounds`); vazio = padrões.
    attribute :sounds, :map do
      allow_nil? false
      default %{}
    end

    timestamps()
  end
end
