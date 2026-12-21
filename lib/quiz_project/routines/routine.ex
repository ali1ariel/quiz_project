defmodule QuizProject.Routines.Routine do
  @moduledoc """
  Rotina: um pacote de contexto que uma IA (via MCP) ou o próprio usuário
  segue. `instructions` é o roteiro em texto livre; o que ele usa (plano,
  prioridade, livro...) fica em `QuizProject.Routines.Association`.
  """
  use Ash.Resource,
    domain: QuizProject.Routines,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "routines"
    repo QuizProject.Repo

    references do
      reference :user, on_delete: :delete, on_update: :update
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      accept [:user_id, :name, :instructions]
    end

    update :update do
      accept [:name, :instructions]
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      constraints min_length: 1, max_length: 80
    end

    attribute :instructions, :string do
      allow_nil? false
      default ""
      constraints max_length: 2000, allow_empty?: true
    end

    timestamps()
  end

  relationships do
    belongs_to :user, QuizProject.Accounts.User do
      allow_nil? false
    end

    has_many :associations, QuizProject.Routines.Association
  end
end
