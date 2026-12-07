defmodule Skillpath.Repo.Migrations.CreateUserSkills do
  use Ecto.Migration

  def change do
    create table(:user_skills) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      # Points into the in-memory skill graph (priv/skills.json), not a table.
      add :skill_id, :integer, null: false
      add :level, :integer, null: false
      add :years, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create unique_index(:user_skills, [:user_id, :skill_id])
  end
end
