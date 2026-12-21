defmodule QuizProject.Clocks.Event do
  @moduledoc """
  Um evento de uma `QuizProject.Clocks.Session` de plano: play, pause, seek,
  fim ou parada. Append-only. `from_ms` é o decorrido imediatamente antes e
  `elapsed_ms` o decorrido logo depois; os dois diferem só num seek (e no fim
  por seek). É o suficiente para refazer, a qualquer momento, quanto tempo
  correu em cada etapa e a que horas ela começou (`QuizProject.Plans.RunReport`).
  """
  use Ash.Resource,
    domain: QuizProject.Clocks,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "clock_events"
    repo QuizProject.Repo

    custom_indexes do
      index [:session_id, :at]
    end
  end

  actions do
    defaults [:read]

    create :record do
      accept [:session_id, :type, :at, :from_ms, :elapsed_ms]
    end
  end

  attributes do
    uuid_v7_primary_key :id

    attribute :session_id, :uuid, allow_nil?: false

    attribute :type, :atom do
      allow_nil? false
      constraints one_of: ~w(play pause seek finish stop)a
    end

    attribute :at, :utc_datetime_usec, allow_nil?: false

    attribute :from_ms, :integer do
      allow_nil? false
      constraints min: 0
    end

    attribute :elapsed_ms, :integer do
      allow_nil? false
      constraints min: 0
    end
  end
end
