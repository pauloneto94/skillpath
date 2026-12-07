defmodule Skillpath.Repo.Migrations.CreatePathRevisions do
  use Ecto.Migration

  def change do
    create table(:path_revisions) do
      add :goal_id, references(:goals, on_delete: :delete_all), null: false
      add :number, :integer, null: false
      add :cause, :string, null: false
      add :added, {:array, :integer}, null: false, default: []
      add :removed, {:array, :integer}, null: false, default: []
      add :completed, {:array, :integer}, null: false, default: []
      add :retired, {:array, :integer}, null: false, default: []
      add :kept_done, {:array, :integer}, null: false, default: []
      add :reordered, :boolean, null: false, default: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:path_revisions, [:goal_id, :number])
  end
end
