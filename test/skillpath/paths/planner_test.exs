defmodule Skillpath.Paths.PlannerTest do
  use ExUnit.Case, async: true

  alias Skillpath.Graph
  alias Skillpath.Paths.{GapItem, Planner, Step}

  # JavaScript > Node.js > Next.js; JavaScript > React.js; SQL > PostgreSQL
  @graph Graph.new([
           %{"id" => 7, "name" => "JavaScript", "parent_id" => nil},
           %{"id" => 33, "name" => "Node.js", "parent_id" => 7},
           %{"id" => 113, "name" => "Next.js", "parent_id" => 33},
           %{"id" => 9, "name" => "React.js", "parent_id" => 7},
           %{"id" => 10, "name" => "Vue.js", "parent_id" => 7},
           %{"id" => 92, "name" => "SQL", "parent_id" => nil},
           %{"id" => 14, "name" => "PostgreSQL", "parent_id" => 92}
         ])

  defp target(id, level, source \\ :manual),
    do: %{skill_id: id, target_level: level, source: source}

  defp ids(items), do: Enum.map(items, & &1.skill_id)
  defp item(items, id), do: Enum.find(items, &(&1.skill_id == id))

  test "a target pulls in its ancestors as prerequisites" do
    %{missing: missing} = Planner.gap([target(113, 3)], %{}, [], @graph)

    assert ids(missing) == [7, 33, 113]
    assert %GapItem{kind: :prerequisite, target_level: 2, required_by: [113]} = item(missing, 7)
    assert %GapItem{kind: :target, target_level: 3, current_level: 0} = item(missing, 113)
  end

  test "skills the person already has at the needed level are not missing" do
    %{missing: missing, covered: covered} =
      Planner.gap([target(113, 3), target(14, 3)], %{7 => 4, 92 => 3, 14 => 4}, [], @graph)

    assert ids(missing) == [33, 113]
    assert ids(covered) == [14]
  end

  test "a lower current level shows as a level-up" do
    %{missing: [react]} = Planner.gap([target(9, 4)], %{7 => 3, 9 => 2}, [], @graph)

    assert react.current_level == 2
    assert GapItem.level_up?(react)
  end

  test "a reached target does not pull in its prerequisites" do
    assert %{missing: [], covered: [%GapItem{skill_id: 113}]} =
             Planner.gap([target(113, 3)], %{113 => 3}, [], @graph)
  end

  test "a skill that is both a target and a prerequisite keeps the higher level" do
    %{missing: missing} = Planner.gap([target(113, 3), target(7, 4, :catalog)], %{}, [], @graph)

    assert %GapItem{kind: :target, target_level: 4, sources: [:catalog], required_by: [113]} =
             item(missing, 7)
  end

  test "prerequisites shared by several targets list all of them" do
    %{missing: missing} = Planner.gap([target(113, 3), target(9, 3)], %{}, [], @graph)
    assert item(missing, 7).required_by |> Enum.sort() == [9, 113]
  end

  describe "excluded skills" do
    test "an excluded target is left out with its prerequisites" do
      assert %{missing: []} = Planner.gap([target(113, 3)], %{}, [113], @graph)
    end

    test "an excluded prerequisite is left out but the walk continues past it" do
      %{missing: missing} = Planner.gap([target(113, 3)], %{}, [33], @graph)
      assert ids(missing) == [7, 113]
    end
  end

  test "is deterministic" do
    targets = [target(14, 3), target(113, 3), target(9, 4)]

    assert Planner.gap(targets, %{}, [], @graph) ==
             Planner.gap(Enum.reverse(targets), %{}, [], @graph)
  end

  describe "path/3" do
    defp path(targets, levels) do
      %{missing: missing} = Planner.gap(targets, levels, [], @graph)
      Planner.path(missing, levels, @graph)
    end

    test "every skill comes after the missing ancestors it needs" do
      steps = path([target(113, 3), target(14, 3)], %{})
      position = Map.new(steps, &{&1.skill_id, &1.position})

      assert position[7] < position[33]
      assert position[33] < position[113]
      assert position[92] < position[14]
      assert Enum.map(steps, & &1.position) == Enum.to_list(1..5)
    end

    test "foundations that unlock more steps come first" do
      # JavaScript unlocks Node.js and Next.js; SQL only PostgreSQL.
      assert [%Step{skill_id: 7, unlocks: [33, 113]} | _] =
               path([target(113, 3), target(14, 3)], %{})
    end

    test "a known sibling makes a skill cheaper and is reported" do
      # Knows Vue.js and JavaScript: React.js is a sibling of Vue.js.
      [react] = path([target(9, 3)], %{7 => 3, 10 => 4})

      assert %Step{transfer_from: [10], effort: :medium, from_level: 0, to_level: 3} = react
    end

    test "effort grows with the level jump" do
      assert [%Step{effort: :small}] = path([target(14, 3)], %{92 => 3, 14 => 2})
      assert [%Step{effort: :large}] = path([target(14, 4)], %{92 => 3})
    end

    test "quick wins come first among equally unlocking skills" do
      steps = path([target(9, 4), target(14, 3)], %{7 => 3, 92 => 3, 14 => 2})
      assert Enum.map(steps, & &1.skill_id) == [14, 9]
    end

    test "is empty when nothing is missing" do
      assert path([target(9, 3)], %{9 => 3}) == []
    end
  end
end
