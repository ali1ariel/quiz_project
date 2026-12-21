defmodule QuizProject.Routines.Association do
  @moduledoc """
  Vínculo de uma rotina com algo do app: plano, prioridade, categoria, livro
  ou quiz. `description` diz à IA (ou a você) o que fazer com aquilo.

  O alvo é opcional: sem alvo, a associação é um espaço aberto (slot) do
  `type` — "livro a ser lido" — que quem executa a rotina preenche. Só a
  chave do próprio `type` pode estar preenchida; apagar o alvo zera a chave
  (`nilify`) e a associação vira um slot, em vez de sumir ou quebrar. Mesmo
  padrão de `QuizProject.Priorities.HistoryLog`.
  """
  use Ash.Resource,
    domain: QuizProject.Routines,
    data_layer: AshPostgres.DataLayer

  @types ~w(plan priority category book quiz)a
  @target_keys %{
    plan: :plan_id,
    priority: :item_id,
    category: :category_id,
    book: :material_id,
    quiz: :quiz_id
  }

  def types, do: @types

  postgres do
    table "routine_associations"
    repo QuizProject.Repo

    references do
      reference :routine, on_delete: :delete, on_update: :update
      reference :plan, on_delete: :nilify, on_update: :update
      reference :item, on_delete: :nilify, on_update: :update
      reference :category, on_delete: :nilify, on_update: :update
      reference :material, on_delete: :nilify, on_update: :update
      reference :quiz, on_delete: :nilify, on_update: :update
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      accept [
        :routine_id,
        :type,
        :description,
        :position,
        :plan_id,
        :item_id,
        :category_id,
        :material_id,
        :quiz_id
      ]

      validate fn changeset, _context ->
        type = Ash.Changeset.get_attribute(changeset, :type)
        allowed = Map.get(@target_keys, type)

        extra =
          @target_keys
          |> Map.values()
          |> Enum.reject(&(&1 == allowed))
          |> Enum.filter(&Ash.Changeset.get_attribute(changeset, &1))

        if extra == [] do
          :ok
        else
          {:error, field: hd(extra), message: "não combina com o tipo da associação"}
        end
      end
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :type, :atom do
      allow_nil? false
      constraints one_of: @types
    end

    attribute :description, :string do
      allow_nil? false
      constraints min_length: 1, max_length: 200
    end

    attribute :position, :integer do
      allow_nil? false
      default 0
    end

    timestamps()
  end

  relationships do
    belongs_to :routine, QuizProject.Routines.Routine do
      allow_nil? false
    end

    belongs_to :plan, QuizProject.Plans.Plan
    belongs_to :item, QuizProject.Priorities.Item
    belongs_to :category, QuizProject.Priorities.Category

    belongs_to :material, QuizProject.AdaptiveStudy.StudyMaterial

    belongs_to :quiz, QuizProject.Quizzes.Quiz
  end
end
