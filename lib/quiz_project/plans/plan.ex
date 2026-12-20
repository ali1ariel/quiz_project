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
      accept [:owner_key, :name, :description, :tree, :sounds, :template]
    end

    # Só nome e descrição: é o que um template aceita mudar (árvore e sons, não).
    update :update_details do
      accept [:name, :description]
    end

    # `template` não entra aqui: a marca só se define na criação e nunca muda.
    update :update do
      accept [:name, :description, :tree, :sounds]
      validate attribute_equals(:template, false), message: "template não pode ser editado"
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

    # Modelo: nasce assim e nunca é editável (nem tem como deixar de ser).
    attribute :template, :boolean do
      allow_nil? false
      default false
    end

    timestamps()
  end
end
