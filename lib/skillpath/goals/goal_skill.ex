defmodule Skillpath.Goals.GoalSkill do
  @moduledoc """
  A skill the goal requires, and where that requirement came from.

  Sources:

    * `:catalog` — part of a role in `priv/roles.json`
    * `:text` — named in the goal's title or description
    * `:agent` — suggested by the LLM
    * `:manual` — added by the person
    * `:prerequisite` — only used to record that the person removed a
      prerequisite from the gap; such rows are always `excluded`

  `excluded: true` means the person removed the skill from the gap. The
  row is kept so the removal survives when suggestions are recalculated.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}
  import Ecto.Changeset

  alias Skillpath.Goals.Goal
  alias Skillpath.Graph

  @sources ~w(catalog text agent manual prerequisite)a
  @derived_sources ~w(catalog text agent)a

  schema "goal_skills" do
    field :skill_id, :integer
    field :target_level, :integer, default: 3
    field :source, Ecto.Enum, values: @sources
    field :reason, :string
    field :excluded, :boolean, default: false

    belongs_to :goal, Goal

    timestamps(type: :utc_datetime)
  end

  @doc "Sources that are recalculated from the goal text, as opposed to chosen by the person."
  @spec derived_sources() :: [atom()]
  def derived_sources, do: @derived_sources

  @doc """
  Casts only what a person picks: the skill and its target level.
  `source`, `reason` and `excluded` are set by the `Goals` context.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(goal_skill, attrs) do
    goal_skill
    |> cast(attrs, [:skill_id, :target_level])
    |> validate_required([:skill_id, :target_level, :source])
    |> validate_inclusion(:target_level, 1..5)
    |> validate_length(:reason, max: 255)
    |> validate_change(:skill_id, fn :skill_id, id ->
      if Graph.member?(id), do: [], else: [skill_id: "is not in the skill graph"]
    end)
    |> unique_constraint([:goal_id, :skill_id], message: "is already part of the goal")
  end
end
