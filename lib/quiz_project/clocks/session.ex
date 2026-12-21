defmodule QuizProject.Clocks.Session do
  @moduledoc """
  Uma execução de um contador: abre no primeiro play a partir de `idle` e
  fecha quando o contador termina (`:completed`), é concluído antes do fim
  (`:concluded`, com o decorrido real em `elapsed_ms`) ou é zerado
  (`:stopped`). Fica `:in_progress` enquanto nenhuma dessas coisas acontece.

  Append-only e sem limite de retenção. `name`, `color` e `mode` são cópias do
  contador na hora do play: configurar o contador depois não reescreve o passado.
  `clock_id` não é chave estrangeira — o histórico sobrevive ao contador.

  Execuções de plano (`plan_id` e `steps` preenchidos) também têm eventos
  (`QuizProject.Clocks.Event`); as do cronômetro simples só guardam o resumo.
  """
  use Ash.Resource,
    domain: QuizProject.Clocks,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "clock_sessions"
    repo QuizProject.Repo

    custom_indexes do
      index [:owner_key, :started_at]
      index [:clock_id]
      index [:plan_id, :started_at]
    end
  end

  actions do
    defaults [:read]

    create :open do
      accept [
        :clock_id,
        :owner_key,
        :name,
        :color,
        :mode,
        :planned_ms,
        :started_at,
        :plan_id,
        :steps
      ]
    end

    update :close do
      accept [:outcome, :ended_at, :elapsed_ms]
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :clock_id, :uuid, allow_nil?: false

    attribute :owner_key, :string do
      allow_nil? false
      constraints max_length: 255
    end

    attribute :name, :string do
      constraints max_length: 80
    end

    attribute :color, :string do
      allow_nil? false
      constraints max_length: 16
    end

    attribute :mode, :atom do
      allow_nil? false
      constraints one_of: ~w(countdown countup)a
    end

    # Duração do contador ao iniciar; nil em count-up sem limite.
    attribute :planned_ms, :integer

    # Só nas execuções de plano: o plano (sem chave estrangeira, o histórico
    # sobrevive a ele) e as etapas como estavam ao iniciar. `name` é o do plano.
    attribute :plan_id, :uuid

    attribute :steps, {:array, :map}

    attribute :started_at, :utc_datetime_usec, allow_nil?: false

    attribute :ended_at, :utc_datetime_usec

    attribute :elapsed_ms, :integer do
      constraints min: 0
    end

    attribute :outcome, :atom do
      allow_nil? false
      default :in_progress
      constraints one_of: ~w(in_progress completed concluded stopped)a
    end

    timestamps()
  end
end
