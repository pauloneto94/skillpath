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
end
