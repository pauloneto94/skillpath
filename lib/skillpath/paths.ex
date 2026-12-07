defmodule Skillpath.Paths do
  @moduledoc """
  Gap analysis and learning paths for a person's goal. The planning
  itself lives in the pure `Skillpath.Paths.Planner`; this module loads
  what it needs from the database.
  """

  alias Skillpath.Goals
  alias Skillpath.Goals.Goal
  alias Skillpath.Paths.Planner
  alias Skillpath.Profiles
  alias Skillpath.Profiles.User

  @doc "The gap between the person's profile and their goal."
  @spec gap(User.t(), Goal.t() | nil) :: Planner.gap()
  def gap(%User{}, nil), do: %{missing: [], covered: []}

  def gap(%User{} = user, %Goal{} = goal) do
    Planner.gap(Goals.targets(goal), Profiles.skill_levels(user), Goals.excluded_ids(goal))
  end

  @doc "The gap and the learning path that closes it, from one read of the profile."
  @spec plan(User.t(), Goal.t() | nil) :: %{
          missing: [Skillpath.Paths.GapItem.t()],
          covered: [Skillpath.Paths.GapItem.t()],
          steps: [Skillpath.Paths.Step.t()]
        }
  def plan(%User{}, nil), do: %{missing: [], covered: [], steps: []}

  def plan(%User{} = user, %Goal{} = goal) do
    levels = Profiles.skill_levels(user)
    gap = Planner.gap(Goals.targets(goal), levels, Goals.excluded_ids(goal))
    Map.put(gap, :steps, Planner.path(gap.missing, levels))
  end
end
