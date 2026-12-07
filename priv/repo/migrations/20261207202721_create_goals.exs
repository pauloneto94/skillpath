defmodule Skillpath.Repo.Migrations.CreateGoals do
  use Ecto.Migration

  def change do
    create table(:goals) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :kind, :string, null: false
      add :title, :string, null: false
      add :description, :text

      timestamps(type: :utc_datetime)
    end

    # One active goal per person; changing the goal edits this row.
    create unique_index(:goals, [:user_id])
  end
end
