defmodule QuizProject.Repo.Migrations.AddClockPauseOverrides do
  use Ecto.Migration

  def change do
    alter table(:clocks) do
      add :pause_overrides, :map, null: false, default: %{}
    end
  end
end
