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

    # Arquivar tira o plano das listas sem apagar nada (execuções e histórico
    # ficam); desarquivar traz de volta.
    update :archive do
      change set_attribute(:archived_at, &DateTime.utc_now/0)
    end

    update :unarchive do
      change set_attribute(:archived_at, nil)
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

    attribute :archived_at, :utc_datetime_usec

    timestamps()
  end
end
