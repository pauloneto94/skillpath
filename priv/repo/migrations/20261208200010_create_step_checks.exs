defmodule Skillpath.Repo.Migrations.CreateStepChecks do
  use Ecto.Migration

  def change do
    create table(:step_checks) do
      add :goal_id, references(:goals, on_delete: :delete_all), null: false
      add :skill_id, :integer, null: false
      add :to_level, :integer, null: false
      add :question, :text, null: false
      add :score, :integer, null: false
      add :outcome, :string, null: false
      add :feedback, :text, null: false
      add :graded_by, :string, null: false
      add :fallback_reason, :string

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:step_checks, [:goal_id, :skill_id])
  end
end
