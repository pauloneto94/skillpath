defmodule Skillpath.Profiles.UserSkill do
  @moduledoc """
  A skill a user already has, with a self-assessed level and years of
  hands-on experience. `skill_id` points into `Skillpath.Graph`.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}
  import Ecto.Changeset

  alias Skillpath.Graph
  alias Skillpath.Profiles.User

  @levels %{
    1 => "Beginner",
    2 => "Basic",
    3 => "Intermediate",
    4 => "Advanced",
    5 => "Expert"
  }

  schema "user_skills" do
    field :skill_id, :integer
    field :level, :integer
    field :years, :integer, default: 0

    belongs_to :user, User

    timestamps(type: :utc_datetime)
  end

  @doc "Level labels, from 1 (Beginner) to 5 (Expert)."
  @spec levels() :: %{pos_integer() => String.t()}
  def levels, do: @levels

  @spec level_name(pos_integer()) :: String.t()
  def level_name(level), do: Map.fetch!(@levels, level)

  @doc false
  def changeset(user_skill, attrs) do
    user_skill
    |> cast(attrs, [:skill_id, :level, :years])
    |> validate_required([:skill_id, :level, :years])
    |> validate_inclusion(:level, Map.keys(@levels))
    |> validate_number(:years, greater_than_or_equal_to: 0, less_than: 60)
    |> validate_skill_in_graph()
    |> unique_constraint([:user_id, :skill_id], message: "is already in the profile")
  end

  defp validate_skill_in_graph(changeset) do
    validate_change(changeset, :skill_id, fn :skill_id, id ->
      if Graph.member?(id), do: [], else: [skill_id: "is not in the skill graph"]
    end)
  end
end
