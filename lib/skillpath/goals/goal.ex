defmodule Skillpath.Goals.Goal do
  @moduledoc """
  What a person wants to reach: a role, a project or a new stack.
  Each person has one active goal; changing it edits this record.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}
  import Ecto.Changeset

  alias Skillpath.Goals.GoalSkill
  alias Skillpath.Profiles.User

  @kinds ~w(role project stack)a

  @type kind :: :role | :project | :stack

  schema "goals" do
    field :kind, Ecto.Enum, values: @kinds
    field :title, :string
    field :description, :string

    belongs_to :user, User
    has_many :skills, GoalSkill, preload_order: [desc: :target_level, asc: :skill_id]

    timestamps(type: :utc_datetime)
  end

  @spec kinds() :: [kind()]
  def kinds, do: @kinds

  @doc false
  def changeset(goal, attrs) do
    goal
    |> cast(attrs, [:kind, :title, :description])
    |> update_change(:title, &String.trim/1)
    |> validate_required([:kind, :title])
    |> validate_length(:title, max: 120)
    |> validate_length(:description, max: 2_000)
    |> unique_constraint(:user_id)
  end
end
