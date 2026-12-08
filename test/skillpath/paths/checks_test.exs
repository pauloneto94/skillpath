defmodule Skillpath.Paths.ChecksTest do
  use Skillpath.DataCase, async: true

  import Skillpath.ProfilesFixtures

  alias Skillpath.Coach.{Challenge, Verdict}
  alias Skillpath.{Goals, Paths, Profiles}
  alias Skillpath.Paths.{Check, Revision}

  # Skill ids from priv/skills.json
  @javascript 7

  setup do
    user = user_fixture()
    {:ok, goal} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
    {:ok, _} = Paths.sync(user, goal, :goal_changed)
    step = goal |> Paths.get_path() |> Map.fetch!(:next)
    challenge = Challenge.from_graph(step)
    %{user: user, goal: goal, step: step, challenge: challenge}
  end

  defp verdict(score), do: %Verdict{score: score, outcome: Verdict.outcome(score), feedback: "ok"}

  defp level(user, skill_id), do: Map.get(Profiles.skill_levels(user), skill_id, 0)

  test "a passed check completes the step",
       %{user: user, goal: goal, step: step, challenge: challenge} do
    assert {:ok, {%Check{outcome: :passed, graded_by: :agent}, %Revision{cause: :step_proven}}} =
             Paths.record_check(user, goal, challenge, verdict(85), :agent)

    path = Paths.get_path(goal)
    assert Enum.map(path.done, & &1.skill_id) == [@javascript]
    assert level(user, @javascript) == step.to_level
    assert %{@javascript => %Check{score: 85}} = Paths.latest_checks(goal)
  end

  test "partial credit raises one level and keeps the step open",
       %{user: user, goal: goal, challenge: challenge} do
    assert {:ok, {%Check{outcome: :partial}, %Revision{cause: :partial_credit}}} =
             Paths.record_check(user, goal, challenge, verdict(50), {:fallback, :timeout})

    assert level(user, @javascript) == 1
    path = Paths.get_path(goal)
    assert %{skill_id: @javascript, from_level: 1} = path.next

    assert %{@javascript => %Check{graded_by: :graph, fallback_reason: ":timeout"}} =
             Paths.latest_checks(goal)
  end

  test "a failed check changes nothing but is recorded",
       %{user: user, goal: goal, challenge: challenge} do
    assert {:ok, {%Check{outcome: :failed}, nil}} =
             Paths.record_check(user, goal, challenge, verdict(10), :agent)

    assert level(user, @javascript) == 0
    assert Paths.get_path(goal).next.skill_id == @javascript
  end

  test "a step that is not open cannot be checked", %{user: user, goal: goal} do
    challenge = %Challenge{skill_id: 99_999, level: 3, question: "?", key_points: ["a", "b"]}
    assert {:error, :not_found} = Paths.record_check(user, goal, challenge, verdict(90), :agent)
  end
end
