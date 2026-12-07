defmodule Skillpath.Repo.Migrations.CreateGoalSkills do
  use Ecto.Migration

  def change do
    create table(:goal_skills) do
      add :goal_id, references(:goals, on_delete: :delete_all), null: false
      # Points into the in-memory skill graph, not a table.
      add :skill_id, :integer, null: false
      add :target_level, :integer, null: false
      # catalog | text | agent | manual | prerequisite
      add :source, :string, null: false
      add :reason, :string
      add :excluded, :boolean, null: false, default: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:goal_skills, [:goal_id, :skill_id])
  end
end
