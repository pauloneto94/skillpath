defmodule Skillpath.GoalsTest do
  use Skillpath.DataCase, async: false

  import Skillpath.ProfilesFixtures

  alias Skillpath.Goals
  alias Skillpath.Goals.{Catalog, Suggestions}
  alias Skillpath.Paths

  # Skill ids from priv/skills.json
  @php 1
  @javascript 7
  @node 33
  @next 113
  @docker 13
  @kubernetes 88
  @devops 177

  defp source_of(goal, id), do: Enum.find(goal.skills, &(&1.skill_id == id))

  describe "Catalog" do
    test "every role skill exists in the graph" do
      for role <- Catalog.roles() do
        assert length(Catalog.skills(role)) == map_size(role.skills),
               "#{role.name} has unknown skills"
      end
    end

    test "matches roles by whole-word alias" do
      assert [%{name: "DevOps engineer"}] = Catalog.match("I want to move into DevOps")
      assert Catalog.match("I like aqa tests") == []
    end
  end

  describe "Suggestions.from_graph/1" do
    test "combines a catalog role with skills named in the text" do
      suggestions =
        Suggestions.from_graph(%{title: "DevOps engineer", description: "Also learn Redis"})

      by_id = Map.new(suggestions, &{&1.skill_id, &1})

      assert %{source: :catalog, target_level: 4} = by_id[@docker]
      assert %{source: :text, target_level: 3} = by_id[19]
    end

    test "returns nothing when the text names no role or skill" do
      assert Suggestions.from_graph(%{title: "Something new", description: nil}) == []
    end
  end

  describe "title_suggestions/1" do
    test "depends on the kind of goal" do
      assert "DevOps engineer" in Goals.title_suggestions(:role)
      assert "Golang" in Goals.title_suggestions(:stack)
      refute "Golang" in Goals.title_suggestions(:role)
      assert [_ | _] = Goals.title_suggestions(:project)
    end
  end

  describe "set_goal/2" do
    setup do
      %{user: user_fixture()}
    end

    test "creates the goal and its suggested skills", %{user: user} do
      assert {:ok, goal} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
      assert %{source: :text, target_level: 3} = source_of(goal, @next)
    end

    test "editing the goal replaces suggestions but keeps the person's choices", %{user: user} do
      {:ok, goal} = Goals.set_goal(user, %{kind: :role, title: "DevOps engineer"})
      {:ok, _} = Goals.add_skill(goal, %{skill_id: @php, target_level: 4})
      {:ok, _} = Goals.exclude_skill(goal, @kubernetes)

      {:ok, goal} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})

      assert source_of(goal, @next).source == :text
      assert source_of(goal, @docker) == nil
      assert source_of(goal, @php).source == :manual
      assert source_of(goal, @kubernetes).excluded
    end

    test "requires a title", %{user: user} do
      assert {:error, changeset} = Goals.set_goal(user, %{kind: :role, title: ""})
      assert %{title: ["can't be blank"]} = errors_on(changeset)
    end
  end

  describe "adding and removing skills from the gap" do
    setup do
      user = user_fixture() |> with_skills(%{@javascript => 4})
      {:ok, goal} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
      %{user: user, goal: goal}
    end

    defp missing_ids(user) do
      goal = Goals.get_goal(user)
      user |> Paths.gap(goal) |> Map.fetch!(:missing) |> Enum.map(& &1.skill_id)
    end

    test "the gap includes prerequisites from the graph", %{user: user} do
      assert missing_ids(user) == [@node, @next]
    end

    test "add_skill/2 adds a manual target", %{user: user, goal: goal} do
      {:ok, _} = Goals.add_skill(goal, %{"skill_id" => "#{@docker}", "target_level" => "3"})
      assert @docker in missing_ids(user)
    end

    test "a prerequisite can be removed and restored", %{user: user, goal: goal} do
      {:ok, _} = Goals.exclude_skill(goal, @node)
      assert missing_ids(user) == [@next]

      :ok = Goals.restore_skill(goal, @node)
      assert missing_ids(user) == [@node, @next]
      assert Goals.get_goal(user).skills |> Enum.map(& &1.skill_id) == [@next]
    end

    test "a removed target can be added back", %{user: user, goal: goal} do
      {:ok, _} = Goals.exclude_skill(goal, @next)
      assert missing_ids(user) == []

      {:ok, _} = Goals.add_skill(goal, %{skill_id: @next, target_level: 3})
      assert missing_ids(user) == [@node, @next]
    end

    test "add_skill/2 cannot change the source or exclusion", %{user: user, goal: goal} do
      {:ok, goal_skill} =
        Goals.add_skill(goal, %{
          skill_id: @devops,
          target_level: 2,
          source: "agent",
          excluded: true
        })

      assert {goal_skill.source, goal_skill.excluded} == {:manual, false}
      assert @devops in missing_ids(user)
    end
  end
end
