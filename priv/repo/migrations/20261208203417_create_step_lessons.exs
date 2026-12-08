defmodule Skillpath.Repo.Migrations.CreateStepLessons do
  use Ecto.Migration

  def change do
    create table(:step_lessons) do
      add :goal_id, references(:goals, on_delete: :delete_all), null: false
      add :skill_id, :integer, null: false
      add :to_level, :integer, null: false
      add :content, :map, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:step_lessons, [:goal_id, :skill_id, :to_level])
  end
end
