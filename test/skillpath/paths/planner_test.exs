defmodule Skillpath.Paths.PlannerTest do
  use ExUnit.Case, async: true

  alias Skillpath.Graph
  alias Skillpath.Paths.{GapItem, Planner}

  # JavaScript > Node.js > Next.js; JavaScript > React.js; SQL > PostgreSQL
  @graph Graph.new([
           %{"id" => 7, "name" => "JavaScript", "parent_id" => nil},
           %{"id" => 33, "name" => "Node.js", "parent_id" => 7},
           %{"id" => 113, "name" => "Next.js", "parent_id" => 33},
           %{"id" => 9, "name" => "React.js", "parent_id" => 7},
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
end
