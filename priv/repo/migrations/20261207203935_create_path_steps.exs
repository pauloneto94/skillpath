defmodule Skillpath.Repo.Migrations.CreatePathSteps do
  use Ecto.Migration

  def change do
    create table(:path_steps) do
      add :goal_id, references(:goals, on_delete: :delete_all), null: false
      add :skill_id, :integer, null: false
      add :position, :integer, null: false
      add :from_level, :integer, null: false
      add :to_level, :integer, null: false
      add :kind, :string, null: false
      add :effort, :string, null: false
      # pending | active | done | retired
      add :status, :string, null: false
      add :unlocks, {:array, :integer}, null: false, default: []
      add :transfer_from, {:array, :integer}, null: false, default: []
      add :reasons, {:array, :string}, null: false, default: []
      add :completed_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:path_steps, [:goal_id, :skill_id])
  end
end
