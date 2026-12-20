defmodule QuizProject.Clocks.Clock do
  @moduledoc """
  Contador persistido baseado em relógio. `owner_key` é uma chave opaca
  (`"user:<uuid>"`, `"room:<id>"`, …) — o vínculo com usuário, sala ou
  pomodoro fica a cargo do consumidor.

  O tempo corrente não é gravado: `accumulated_ms` + `running_since`
  bastam para qualquer dispositivo recalcular elapsed/remaining.
  """
  use Ash.Resource,
    domain: QuizProject.Clocks,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "clocks"
    repo QuizProject.Repo
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      accept [:owner_key, :mode, :duration_ms]
    end

    update :sync_state do
      accept [:status, :accumulated_ms, :running_since]
    end

    update :set_sounds do
      accept [:sound, :mute_countdown]
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :owner_key, :string do
      allow_nil? false
      constraints max_length: 255
    end

    attribute :mode, :atom do
      allow_nil? false
      constraints one_of: ~w(countdown countup)a
    end

    attribute :status, :atom do
      allow_nil? false
      default :idle
      constraints one_of: ~w(idle running paused finished)a
    end

    attribute :duration_ms, :integer do
      constraints min: 1
    end

    attribute :accumulated_ms, :integer do
      allow_nil? false
      default 0
      constraints min: 0
    end

    attribute :running_since, :utc_datetime_usec

    # Som ao fim do countdown (id de `QuizProject.Plans.Sounds`, ou "none") e mudo
    # do bip dos 3 últimos segundos. O padrão fica gravado aqui, o mesmo som padrão
    # de cronômetro dos planos (um teste confere), sem depender da regra de posição.
    attribute :sound, :string do
      allow_nil? false
      default "software-interface-start"
      constraints max_length: 64
    end

    attribute :mute_countdown, :boolean do
      allow_nil? false
      default false
    end

    timestamps()
  end
end
