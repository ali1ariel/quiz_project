defmodule QuizProject.Priorities.ActivityPlan do
  @moduledoc """
  Ligação N pra N entre atividade e plano de cronômetros: uma atividade pode
  ter vários planos e um plano serve a várias atividades. `plan_id` não é
  histórico — apagar o plano ou a atividade desfaz a ligação.
  """
  use Ash.Resource,
    domain: QuizProject.Priorities,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "priority_activity_plans"
    repo QuizProject.Repo

    references do
      reference :activity, on_delete: :delete, on_update: :update
      reference :plan, on_delete: :delete, on_update: :update
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      accept [:activity_id, :plan_id]
    end
  end

  attributes do
    uuid_primary_key :id
    timestamps()
  end

  relationships do
    belongs_to :activity, QuizProject.Priorities.Activity do
      allow_nil? false
    end

    belongs_to :plan, QuizProject.Plans.Plan do
      allow_nil? false
    end
  end

  identities do
    identity :unique_activity_plan, [:activity_id, :plan_id]
  end
end
