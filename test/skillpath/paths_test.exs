defmodule Skillpath.PathsTest do
  use Skillpath.DataCase, async: false

  import Skillpath.ProfilesFixtures

  alias Skillpath.Coach.{Challenge, Guidance, Verdict}
  alias Skillpath.Coach.Guidance.Concept
  alias Skillpath.{Goals, Paths, Profiles}
  alias Skillpath.Paths.Revision

  # Skill ids from priv/skills.json
  @javascript 7
  @node 33
  @next 113
  @react 9
  @vue 10
  @docker 13

  defp open_ids(goal),
    do: goal |> Paths.get_path() |> Map.fetch!(:open) |> Enum.map(& &1.skill_id)

  defp done_ids(goal),
    do: goal |> Paths.get_path() |> Map.fetch!(:done) |> Enum.map(& &1.skill_id)

  setup do
    user = user_fixture()
    {:ok, goal} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
    {:ok, revision} = Paths.sync(user, goal, :goal_changed)
    %{user: user, goal: goal, first: revision}
  end

  test "the first sync stores the path and records its creation", %{goal: goal, first: first} do
    assert %Revision{number: 1, cause: :created, added: [@javascript, @node, @next]} = first

    path = Paths.get_path(goal)
    assert Enum.map(path.open, & &1.status) == [:active, :pending, :pending]
    assert path.next.skill_id == @javascript
    assert path.progress == %{done: 0, total: 3, percent: 0}
  end

  test "syncing without changes records nothing", %{user: user, goal: goal} do
    assert {:ok, nil} = Paths.sync(user, goal, :profile_changed)
    assert length(Paths.get_path(goal).revisions) == 1
  end

  test "people/0 lists everyone with their goal and progress", %{user: user, goal: goal} do
    {:ok, _} = Paths.complete_step(user, goal, @javascript)
    other = user_fixture(%{name: "Zed"})

    people = Map.new(Paths.people(), &{&1.id, &1})

    assert %{goal: %{id: goal_id}, progress: %{done: 1, total: 3, percent: 33}} =
             people[user.id]

    assert goal_id == goal.id
    assert %{goal: nil, progress: %{done: 0, total: 0}} = people[other.id]
  end

  describe "checks" do
    test "a pass completes the step, once; a challenge for another level is stale",
         %{user: user, goal: goal} do
      challenge = goal |> Paths.get_path() |> Map.fetch!(:open) |> hd() |> Challenge.from_graph()
      verdict = %Verdict{score: 90, outcome: :passed, feedback: "Good."}
      stale = %{challenge | level: challenge.level + 1}

      assert {:error, :stale} = Paths.record_check(user, goal, stale, verdict, :agent)

      assert {:ok, {_check, %Revision{cause: :step_proven}}} =
               Paths.record_check(user, goal, challenge, verdict, :agent)

      assert {:error, :not_open} = Paths.record_check(user, goal, challenge, verdict, :agent)
      assert done_ids(goal) == [@javascript]
    end
  end

  describe "lessons" do
    defp lesson(exercise) do
      %Guidance{
        summary: "What JavaScript is for.",
        concepts: [
          %Concept{name: "Functions", explanation: "Values.", example: "f()", code?: true},
          %Concept{name: "Arrays", explanation: "Lists."}
        ],
        exercise: exercise,
        done_when: "You can read it."
      }
    end

    test "a saved lesson reads back as it was, and saving again replaces it", %{goal: goal} do
      path = Paths.get_path(goal)
      step = hd(path.open)

      assert {:ok, _} = Paths.save_lesson(goal, step, lesson("First"))
      assert %{@javascript => saved} = Paths.lessons(goal, path.open)
      assert saved == lesson("First")

      assert {:ok, _} = Paths.save_lesson(goal, step, lesson("Second"))
      assert %{@javascript => %Guidance{exercise: "Second"}} = Paths.lessons(goal, path.open)
    end

    test "a lesson for another target level is not offered", %{goal: goal} do
      path = Paths.get_path(goal)
      step = hd(path.open)
      {:ok, _} = Paths.save_lesson(goal, %{step | to_level: step.to_level + 1}, lesson("Higher"))

      assert Paths.lessons(goal, path.open) == %{}
      assert Paths.lessons(nil, []) == %{}
    end
  end

  describe "completing steps" do
    test "marks the step done, raises the profile and activates the next", %{
      user: user,
      goal: goal
    } do
      assert {:ok, %Revision{cause: :step_completed, completed: [@javascript]}} =
               Paths.complete_step(user, goal, @javascript)

      path = Paths.get_path(goal)
      assert done_ids(goal) == [@javascript]
      assert path.next.skill_id == @node
      assert path.progress == %{done: 1, total: 3, percent: 33}
      assert Profiles.skill_levels(user)[@javascript] == 2
    end

    test "a step is also done when the profile reaches its level", %{user: user, goal: goal} do
      {:ok, _} = Profiles.put_skill(user, %{skill_id: @node, level: 4, years: 2})
      {:ok, revision} = Paths.sync(user, goal, :profile_changed)

      assert revision.completed == [@node]
      assert done_ids(goal) == [@node]
      assert open_ids(goal) == [@javascript, @next]
    end

    test "completing every step finishes the path", %{user: user, goal: goal} do
      for id <- [@javascript, @node, @next], do: {:ok, _} = Paths.complete_step(user, goal, id)

      path = Paths.get_path(goal)
      assert path.next == nil
      assert path.progress.percent == 100
      assert done_ids(goal) == [@javascript, @node, @next]
    end

    test "only open steps can be completed", %{user: user, goal: goal} do
      {:ok, _} = Paths.complete_step(user, goal, @javascript)
      assert {:error, :not_open} = Paths.complete_step(user, goal, @javascript)
      assert {:error, :not_found} = Paths.complete_step(user, goal, @docker)
    end
  end

  describe "when the path changes" do
    test "a new goal keeps done steps it still needs and retires the rest", %{
      user: user,
      goal: goal
    } do
      {:ok, _} = Paths.complete_step(user, goal, @javascript)
      {:ok, _} = Paths.complete_step(user, goal, @node)

      # React.js still builds on JavaScript, but not on Node.js.
      {:ok, goal} = Goals.set_goal(user, %{kind: :stack, title: "Learn React.js"})
      {:ok, revision} = Paths.sync(user, goal, :goal_changed)

      assert %Revision{
               cause: :goal_changed,
               added: [@react],
               removed: [@next],
               retired: [@node],
               kept_done: [@javascript]
             } = revision

      path = Paths.get_path(goal)
      assert done_ids(goal) == [@javascript]
      assert Enum.map(path.retired, & &1.skill_id) == [@node]
      assert path.progress == %{done: 1, total: 2, percent: 50}
    end

    test "editing the gap adds and removes open steps", %{user: user, goal: goal} do
      {:ok, _} = Goals.add_skill(goal, %{skill_id: @docker, target_level: 2})
      {:ok, _} = Goals.exclude_skill(goal, @node)
      {:ok, revision} = Paths.sync(user, Goals.get_goal(user), :gap_edited)

      assert %Revision{cause: :gap_edited, added: [@docker], removed: [@node]} = revision
      assert @docker in open_ids(goal)
      refute @node in open_ids(goal)
    end

    test "learning a sibling can reorder the remaining steps", %{user: user} do
      {:ok, goal} = Goals.set_goal(user, %{kind: :stack, title: "React.js and Docker"})
      {:ok, _} = Paths.sync(user, goal, :goal_changed)
      before = open_ids(goal)

      # Knowing Vue.js makes React.js a smaller step.
      {:ok, _} = Profiles.put_skill(user, %{skill_id: @vue, level: 4, years: 2})
      {:ok, revision} = Paths.sync(user, goal, :profile_changed)

      assert open_ids(goal) != before
      assert revision.reordered
    end
  end
end
