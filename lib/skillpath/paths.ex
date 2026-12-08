defmodule Skillpath.Paths do
  @moduledoc """
  Gap analysis, learning paths and progress for a person's goal.

  Planning lives in the pure `Skillpath.Paths.Planner`. This module
  stores the result as `PathStep` rows so progress has somewhere to live,
  and records a `Revision` whenever the path changes.

  ## When is a step done?

  When the person's profile reaches the step's target level. Marking a
  step as done (`complete_step/3`) raises the level in the profile and
  syncs; editing the profile directly has the same effect. Either way
  the step moves to `:done`, and the next open step becomes `:active`.

  ## What happens when the path changes?

  `sync/3` re-plans from the current profile and goal, then:

    * open steps are replaced by the new plan (added, removed, reordered)
    * done steps are kept; a done step the goal no longer needs becomes
      `:retired`, and comes back if the goal needs it again
    * a done step whose skill the goal now needs at a higher level is
      reopened as a new step
    * the change is recorded as a revision with its cause
  """

  import Ecto.Query

  alias Skillpath.Coach.{Challenge, Guidance, Verdict}
  alias Skillpath.Goals
  alias Skillpath.Goals.Goal
  alias Skillpath.Graph
  alias Skillpath.Paths.{Check, Lesson, PathStep, Planner, Revision, Step}
  alias Skillpath.Profiles
  alias Skillpath.Profiles.User
  alias Skillpath.Repo

  @type progress :: %{done: non_neg_integer(), total: non_neg_integer(), percent: 0..100}

  @type path :: %{
          open: [PathStep.t()],
          done: [PathStep.t()],
          retired: [PathStep.t()],
          next: PathStep.t() | nil,
          progress: progress(),
          revisions: [Revision.t()]
        }

  ## Gap

  @doc "The gap between the person's profile and their goal."
  @spec gap(User.t(), Goal.t() | nil) :: Planner.gap()
  def gap(%User{}, nil), do: %{missing: [], covered: []}

  def gap(%User{} = user, %Goal{} = goal) do
    Planner.gap(Goals.targets(goal), Profiles.skill_levels(user), Goals.excluded_ids(goal))
  end

  @doc """
  Everything a person's page shows about their goal, in one call: the
  gap, the stored path, the latest check and stored lesson of each step,
  and which skills the goal targets or the person removed.
  """
  @spec overview(User.t(), Goal.t() | nil) :: %{
          gap: Planner.gap(),
          path: path(),
          last_checks: %{integer() => Check.t()},
          lessons: %{integer() => Guidance.t()},
          excluded_ids: [integer()],
          target_ids: [integer()]
        }
  def overview(%User{} = user, nil) do
    %{
      gap: gap(user, nil),
      path: get_path(nil),
      last_checks: %{},
      lessons: %{},
      excluded_ids: [],
      target_ids: []
    }
  end

  def overview(%User{} = user, %Goal{} = goal) do
    targets = Goals.targets(goal)
    excluded = Goals.excluded_ids(goal)
    path = get_path(goal)

    %{
      gap: Planner.gap(targets, Profiles.skill_levels(user), excluded),
      path: path,
      last_checks: latest_checks(goal),
      lessons: lessons(goal, path.open),
      excluded_ids: excluded,
      target_ids: Enum.map(targets, & &1.skill_id)
    }
  end

  ## Path

  @doc "The stored path of a goal, grouped for display, with its revisions newest first."
  @spec get_path(Goal.t() | nil) :: path()
  def get_path(nil) do
    %{open: [], done: [], retired: [], next: nil, progress: progress(0, 0), revisions: []}
  end

  def get_path(%Goal{id: goal_id}) do
    by_status =
      PathStep
      |> where(goal_id: ^goal_id)
      |> order_by(:position)
      |> Repo.all()
      |> Enum.group_by(&if(PathStep.open?(&1), do: :open, else: &1.status))

    open = Map.get(by_status, :open, [])
    done = Map.get(by_status, :done, [])

    %{
      open: open,
      done: done,
      retired: Map.get(by_status, :retired, []),
      next: Enum.find(open, &(&1.status == :active)),
      progress: progress(length(done), length(done) + length(open)),
      revisions: Revision |> where(goal_id: ^goal_id) |> order_by(desc: :number) |> Repo.all()
    }
  end

  @doc """
  Everyone, with their goal and how far along its path they are, for
  the list of people. Three queries, however many people there are.
  """
  @spec people() :: [
          %{id: integer(), user: User.t(), goal: Goal.t() | nil, progress: progress()}
        ]
  def people do
    users = Profiles.list_users()
    goals = Goals.goals_by_user(users)
    counts = goals |> Map.values() |> step_counts()

    for user <- users do
      goal = goals[user.id]
      %{done: done, open: open} = Map.get(counts, goal && goal.id, %{done: 0, open: 0})
      %{id: user.id, user: user, goal: goal, progress: progress(done, done + open)}
    end
  end

  defp step_counts(goals) do
    ids = Enum.map(goals, & &1.id)

    PathStep
    |> where([s], s.goal_id in ^ids and s.status != :retired)
    |> group_by([s], [s.goal_id, s.status])
    |> select([s], {s.goal_id, s.status, count(s.id)})
    |> Repo.all()
    |> Enum.reduce(%{}, fn {goal_id, status, n}, acc ->
      key = if status == :done, do: :done, else: :open

      acc
      |> Map.put_new(goal_id, %{done: 0, open: 0})
      |> update_in([goal_id, key], &(&1 + n))
    end)
  end

  @doc """
  Re-plans the path from the current profile and goal and stores it.
  Returns the revision recorded for this change, or `nil` when the path
  did not change.
  """
  @spec sync(User.t(), Goal.t(), Revision.cause()) ::
          {:ok, Revision.t() | nil} | {:error, Ecto.Changeset.t()}
  def sync(%User{} = user, %Goal{} = goal, cause) do
    Repo.transact(fn -> do_sync(user, goal, cause) end)
  end

  @doc """
  Marks a step as done by raising the skill in the profile to the step's
  target level, then syncs the path.
  """
  @spec complete_step(User.t(), Goal.t(), integer()) ::
          {:ok, Revision.t() | nil} | {:error, :not_found | :not_open | Ecto.Changeset.t()}
  def complete_step(%User{} = user, %Goal{} = goal, skill_id) do
    Repo.transact(fn ->
      with {:ok, step} <- fetch_open_step(goal, skill_id),
           {:ok, _} <- Profiles.raise_level(user, skill_id, step.to_level) do
        do_sync(user, goal, :step_completed)
      end
    end)
  end

  defp fetch_open_step(%Goal{id: goal_id}, skill_id) do
    case Repo.get_by(PathStep, goal_id: goal_id, skill_id: skill_id) do
      nil -> {:error, :not_found}
      step -> if PathStep.open?(step), do: {:ok, step}, else: {:error, :not_open}
    end
  end

  ## Checks

  @doc """
  Records a check on an open step and applies its outcome, in one
  transaction:

    * `:passed` — the profile reaches the step's target level (the step
      is done), recorded as `:step_proven`
    * `:partial` — the profile goes up one level when that still leaves
      the step open, recorded as `:partial_credit`
    * `:failed` — the path does not change

  `graded_by` is `:agent` or `{:fallback, reason}`, as `Skillpath.Coach`
  returns it. A challenge written for another target level (the step
  moved since it was asked) is refused as `:stale`.
  """
  @spec record_check(
          User.t(),
          Goal.t(),
          Challenge.t(),
          Verdict.t(),
          :agent | {:fallback, term()}
        ) ::
          {:ok, {Check.t(), Revision.t() | nil}}
          | {:error, :not_found | :not_open | :stale | Ecto.Changeset.t()}
  def record_check(%User{} = user, %Goal{} = goal, %Challenge{} = challenge, verdict, graded_by) do
    Repo.transact(fn ->
      with {:ok, step} <- fetch_open_step(goal, challenge.skill_id),
           :ok <- same_level(challenge, step),
           {:ok, check} <- insert_check(goal, step, challenge, verdict, graded_by),
           {:ok, revision} <- apply_outcome(user, goal, step, verdict.outcome) do
        {:ok, {check, revision}}
      end
    end)
  end

  @doc "The latest check per skill for a goal, as `%{skill_id => Check}`."
  @spec latest_checks(Goal.t() | nil) :: %{integer() => Check.t()}
  def latest_checks(nil), do: %{}

  def latest_checks(%Goal{id: goal_id}) do
    Check
    |> where(goal_id: ^goal_id)
    |> order_by(asc: :inserted_at, asc: :id)
    |> Repo.all()
    |> Map.new(&{&1.skill_id, &1})
  end

  ## Lessons

  @doc """
  Stores the agent's lesson for a step, replacing an earlier one for the
  same skill and target level.
  """
  @spec save_lesson(Goal.t(), PathStep.t(), Guidance.t()) ::
          {:ok, Lesson.t()} | {:error, Ecto.Changeset.t()}
  def save_lesson(%Goal{id: goal_id}, %PathStep{} = step, %Guidance{} = lesson) do
    Repo.insert(
      %Lesson{
        goal_id: goal_id,
        skill_id: step.skill_id,
        to_level: step.to_level,
        content: Guidance.to_answer(lesson)
      },
      on_conflict: {:replace, [:content, :updated_at]},
      conflict_target: [:goal_id, :skill_id, :to_level]
    )
  end

  @doc """
  The stored lessons of a goal's open steps, as `%{skill_id => Guidance}`.
  A lesson written for another target level, or one that no longer
  reads as a valid lesson, is left out.
  """
  @spec lessons(Goal.t() | nil, [PathStep.t()]) :: %{integer() => Guidance.t()}
  def lessons(nil, _steps), do: %{}

  def lessons(%Goal{id: goal_id}, steps) do
    wanted = MapSet.new(steps, &{&1.skill_id, &1.to_level})

    for %Lesson{} = row <- Repo.all(where(Lesson, goal_id: ^goal_id)),
        MapSet.member?(wanted, {row.skill_id, row.to_level}),
        {:ok, lesson} <- [Guidance.from_answer(row.content)],
        into: %{},
        do: {row.skill_id, lesson}
  end

  defp same_level(%Challenge{level: level}, %PathStep{to_level: level}), do: :ok
  defp same_level(_challenge, _step), do: {:error, :stale}

  defp insert_check(goal, step, challenge, verdict, graded_by) do
    {by, reason} =
      case graded_by do
        :agent -> {:agent, nil}
        {:fallback, reason} -> {:graph, inspect(reason)}
      end

    Repo.insert(%Check{
      goal_id: goal.id,
      skill_id: step.skill_id,
      to_level: step.to_level,
      question: challenge.question,
      score: verdict.score,
      outcome: verdict.outcome,
      feedback: verdict.feedback,
      graded_by: by,
      fallback_reason: reason
    })
  end

  defp apply_outcome(user, goal, step, :passed) do
    with {:ok, _} <- Profiles.raise_level(user, step.skill_id, step.to_level) do
      do_sync(user, goal, :step_proven)
    end
  end

  defp apply_outcome(user, goal, %PathStep{from_level: from, to_level: to} = step, :partial)
       when from + 1 < to do
    with {:ok, _} <- Profiles.raise_level(user, step.skill_id, from + 1) do
      do_sync(user, goal, :partial_credit)
    end
  end

  defp apply_outcome(_user, _goal, _step, _outcome), do: {:ok, nil}

  defp do_sync(user, goal, cause) do
    levels = Profiles.skill_levels(user)
    targets = Goals.targets(goal)
    gap = Planner.gap(targets, levels, Goals.excluded_ids(goal))
    planned = Planner.path(gap.missing, levels)
    planned_ids = MapSet.new(planned, & &1.skill_id)
    relevant = relevant_ids(targets)
    now = DateTime.utc_now(:second)

    stored = PathStep |> where(goal_id: ^goal.id) |> order_by(:position) |> Repo.all()
    {open, closed} = Enum.split_with(stored, &PathStep.open?/1)
    {newly_done, still_open} = Enum.split_with(open, &reached?(&1, levels))

    # A closed step the plan needs again (a higher level) is reopened.
    {reopened, closed} = Enum.split_with(closed, &MapSet.member?(planned_ids, &1.skill_id))

    # Every finished step, as {stored row, previous status, completed_at},
    # in the order it was finished.
    finished =
      (Enum.map(closed, &{&1, &1.status, &1.completed_at}) ++
         Enum.map(newly_done, &{&1, :open, now}))
      |> Enum.map(fn {row, was, completed_at} ->
        status = if MapSet.member?(relevant, row.skill_id), do: :done, else: :retired
        %{row: row, was: was, status: status, completed_at: completed_at}
      end)
      |> Enum.sort_by(&{DateTime.to_unix(&1.completed_at), &1.row.position})

    {kept, retired} = Enum.split_with(finished, &(&1.status == :done))

    delete_ids = Enum.map(still_open ++ reopened, & &1.id)
    {_, _} = PathStep |> where([s], s.id in ^delete_ids) |> Repo.delete_all()

    # Done steps lead the path in the order they were finished; retired
    # steps sit outside it.
    placed = Enum.with_index(kept, 1) ++ Enum.map(retired, &{&1, 0})

    with :ok <- update_finished(placed) do
      insert_planned(goal, planned, length(kept), now)
      record_changes(goal, cause, stored, still_open, planned, newly_done, finished)
    end
  end

  defp update_finished(placed) do
    Enum.reduce_while(placed, :ok, fn {step, position}, :ok ->
      step.row
      |> Ecto.Changeset.change(
        status: step.status,
        completed_at: step.completed_at,
        position: position
      )
      |> Repo.update()
      |> case do
        {:ok, _row} -> {:cont, :ok}
        {:error, _changeset} = error -> {:halt, error}
      end
    end)
  end

  defp record_changes(goal, cause, stored, still_open, planned, newly_done, finished) do
    old_ids = Enum.map(still_open, & &1.skill_id)
    new_ids = Enum.map(planned, & &1.skill_id)
    first? = stored == [] and not Repo.exists?(where(Revision, goal_id: ^goal.id))

    changes = %{
      added: new_ids -- old_ids,
      removed: old_ids -- new_ids,
      completed: Enum.map(newly_done, & &1.skill_id),
      retired:
        for(%{status: :retired, was: was} = s <- finished, was != :retired, do: s.row.skill_id),
      kept_done: for(%{status: :done, was: :done} = s <- finished, do: s.row.skill_id),
      reordered: common_order(old_ids, new_ids) != common_order(new_ids, old_ids)
    }

    # Partial credit changes a level, not the list of steps; it is still
    # worth a line in the history.
    record_revision(
      goal,
      if(first?, do: :created, else: cause),
      changes,
      first? or cause == :partial_credit
    )
  end

  defp insert_planned(goal, planned, offset, now) do
    rows =
      planned
      |> Enum.map(fn %Step{} = step ->
        %{
          goal_id: goal.id,
          skill_id: step.skill_id,
          position: offset + step.position,
          from_level: step.from_level,
          to_level: step.to_level,
          kind: step.kind,
          effort: step.effort,
          status: if(step.position == 1, do: :active, else: :pending),
          unlocks: step.unlocks,
          transfer_from: step.transfer_from,
          reasons: step.reasons,
          inserted_at: now,
          updated_at: now
        }
      end)

    {_, _} = Repo.insert_all(PathStep, rows)
    :ok
  end

  defp record_revision(goal, cause, changes, force?) do
    changed? =
      force? or changes.reordered or
        Enum.any?(
          [changes.added, changes.removed, changes.completed, changes.retired],
          &(&1 != [])
        )

    if changed? do
      number =
        (Repo.one(from r in Revision, where: r.goal_id == ^goal.id, select: max(r.number)) || 0) +
          1

      %Revision{goal_id: goal.id, number: number, cause: cause}
      |> struct!(changes)
      |> Repo.insert()
    else
      {:ok, nil}
    end
  end

  # Skills the goal needs: its targets and everything they build on.
  defp relevant_ids(targets) do
    targets
    |> Enum.flat_map(fn t -> [t.skill_id | Enum.map(Graph.ancestors(t.skill_id), & &1.id)] end)
    |> MapSet.new()
  end

  defp reached?(%PathStep{skill_id: id, to_level: to_level}, levels),
    do: Map.get(levels, id, 0) >= to_level

  # The ids of `a` that are also in `b`, in `a`'s order.
  defp common_order(a, b), do: Enum.filter(a, &(&1 in b))

  defp progress(done, total) do
    %{done: done, total: total, percent: if(total == 0, do: 0, else: round(done * 100 / total))}
  end
end
