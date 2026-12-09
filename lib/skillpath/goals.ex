defmodule Skillpath.Goals do
  @moduledoc """
  A person's goal and the skills it requires.

  Required skills come from two places: suggestions derived from the
  goal (catalog, text, agent), which are replaced whenever the goal is
  recalculated, and choices the person makes (adding a skill, removing
  one from the gap), which are kept.
  """

  import Ecto.Query

  alias Ecto.Multi
  alias Skillpath.Goals.{Catalog, Goal, GoalSkill, Suggestions}
  alias Skillpath.Graph
  alias Skillpath.Profiles.User
  alias Skillpath.Repo

  @spec get_goal(User.t()) :: Goal.t() | nil
  def get_goal(%User{id: user_id}) do
    Goal
    |> Repo.get_by(user_id: user_id)
    |> Repo.preload(:skills)
  end

  @doc "The goals of several people, as `%{user_id => goal}`, in one query."
  @spec goals_by_user([User.t()]) :: %{integer() => Goal.t()}
  def goals_by_user(users) do
    ids = Enum.map(users, & &1.id)

    Goal
    |> where([g], g.user_id in ^ids)
    |> Repo.all()
    |> Map.new(&{&1.user_id, &1})
  end

  @project_examples [
    "Ship a Next.js app on AWS",
    "Build a REST API with Django",
    "Build a mobile app with Flutter and Firebase",
    "Automate deployments with Docker and Kubernetes",
    "Build a RAG chatbot with LangChain"
  ]

  @stack_examples ~w(TypeScript Python Golang React.js Next.js Docker Kubernetes Terraform)

  @doc "A few titles to offer as one-click ideas for each kind of goal."
  @spec title_ideas(Goal.kind() | nil) :: [String.t()]
  def title_ideas(:stack), do: @stack_examples
  def title_ideas(kind), do: title_suggestions(kind)

  @doc """
  Example titles for each kind of goal, for the goal form: role names
  from the catalog, skill names from the graph for a new stack, and a
  few sample projects.
  """
  @spec title_suggestions(Goal.kind() | nil) :: [String.t()]
  def title_suggestions(:stack), do: Enum.map(Graph.all(), & &1.name)
  def title_suggestions(:project), do: @project_examples
  def title_suggestions(_role), do: Catalog.names()

  @spec change_goal(Goal.t(), map()) :: Ecto.Changeset.t()
  def change_goal(%Goal{} = goal, attrs \\ %{}), do: Goal.changeset(goal, attrs)

  @doc """
  Creates or updates the person's goal, then recalculates graph-based
  suggestions from its text. Returns the goal with skills preloaded.
  """
  @spec set_goal(User.t(), map()) :: {:ok, Goal.t()} | {:error, Ecto.Changeset.t()}
  def set_goal(%User{} = user, attrs) do
    goal = get_goal(user) || %Goal{user_id: user.id}

    with {:ok, goal} <- goal |> Goal.changeset(attrs) |> Repo.insert_or_update() do
      apply_suggestions(goal, Suggestions.from_graph(goal))
    end
  end

  @doc """
  Replaces the derived requirements of a goal with `suggestions`.

  Rows the person chose are kept: manual additions, and every excluded
  skill, so a removal survives the recalculation. A suggestion for a
  skill the person already added or removed is ignored, and so is one
  for a skill outside the graph or a level outside 1..5.
  """
  @spec apply_suggestions(Goal.t(), [map()]) :: {:ok, Goal.t()} | {:error, term()}
  def apply_suggestions(%Goal{id: goal_id} = goal, suggestions) do
    now = DateTime.utc_now(:second)

    rows =
      for %{skill_id: skill_id, target_level: level} = s <- suggestions,
          Graph.member?(skill_id),
          level in 1..5 do
        s
        |> Map.take([:skill_id, :target_level, :source, :reason])
        |> Map.merge(%{goal_id: goal_id, excluded: false, inserted_at: now, updated_at: now})
      end

    derived =
      from gs in GoalSkill,
        where:
          gs.goal_id == ^goal_id and gs.source in ^GoalSkill.derived_sources() and not gs.excluded

    multi =
      Multi.new()
      |> Multi.delete_all(:derived, derived)
      |> Multi.insert_all(:suggestions, GoalSkill, rows,
        on_conflict: :nothing,
        conflict_target: [:goal_id, :skill_id]
      )

    with {:ok, _changes} <- Repo.transact(multi) do
      {:ok, Repo.preload(goal, :skills, force: true)}
    end
  end

  @doc """
  Adds a skill to the goal by hand, or brings back one that was removed.
  """
  @spec add_skill(Goal.t(), map()) :: {:ok, GoalSkill.t()} | {:error, Ecto.Changeset.t()}
  def add_skill(%Goal{id: goal_id}, attrs) do
    %GoalSkill{goal_id: goal_id, source: :manual, excluded: false, reason: "Added by you"}
    |> GoalSkill.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:target_level, :source, :reason, :excluded, :updated_at]},
      conflict_target: [:goal_id, :skill_id],
      returning: true
    )
  end

  @doc """
  Removes a skill from the gap. Works for required skills and for
  prerequisites the planner added, which get an excluded row of their own.
  """
  @spec exclude_skill(Goal.t(), integer()) :: {:ok, GoalSkill.t()} | {:error, Ecto.Changeset.t()}
  def exclude_skill(%Goal{id: goal_id}, skill_id) do
    case Repo.get_by(GoalSkill, goal_id: goal_id, skill_id: skill_id) do
      nil ->
        %GoalSkill{goal_id: goal_id, source: :prerequisite, excluded: true}
        |> GoalSkill.changeset(%{skill_id: skill_id, target_level: 1})
        |> Repo.insert()

      goal_skill ->
        goal_skill |> Ecto.Changeset.change(excluded: true) |> Repo.update()
    end
  end

  @doc "Undoes `exclude_skill/2`."
  @spec restore_skill(Goal.t(), integer()) :: :ok
  def restore_skill(%Goal{id: goal_id}, skill_id) do
    case Repo.get_by(GoalSkill, goal_id: goal_id, skill_id: skill_id) do
      nil ->
        :ok

      %GoalSkill{source: :prerequisite} = goal_skill ->
        {:ok, _} = Repo.delete(goal_skill)

      goal_skill ->
        {:ok, _} = goal_skill |> Ecto.Changeset.change(excluded: false) |> Repo.update()
    end

    :ok
  end

  @doc "Requirements still in play: `[%{skill_id, target_level, source, reason}]`."
  @spec targets(Goal.t()) :: [GoalSkill.t()]
  def targets(%Goal{skills: skills}) when is_list(skills), do: Enum.reject(skills, & &1.excluded)

  @doc "Whether the goal's current requirements include suggestions from the agent."
  @spec agent_suggested?(Goal.t()) :: boolean()
  def agent_suggested?(%Goal{skills: skills}) when is_list(skills),
    do: Enum.any?(skills, &(&1.source == :agent))

  @doc "Ids of the skills the person removed from the gap."
  @spec excluded_ids(Goal.t()) :: [integer()]
  def excluded_ids(%Goal{skills: skills}) when is_list(skills) do
    for %GoalSkill{excluded: true, skill_id: id} <- skills, do: id
  end
end
