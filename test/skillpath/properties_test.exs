defmodule Skillpath.PropertiesTest do
  @moduledoc """
  Properties that must hold for any skill graph, profile and goal, not
  just for the examples in the other tests. StreamData generates the
  inputs and shrinks a failure to the smallest one that breaks the rule.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Skillpath.Coach.{Challenge, Verdict}
  alias Skillpath.Graph
  alias Skillpath.Paths.Planner

  # A forest: each skill's parent, if any, has a lower id, so there is
  # never a loop. That is the shape of priv/skills.json.
  defp forest do
    gen all size <- integer(1..25),
            parents <- list_of(one_of([constant(nil), positive_integer()]), length: size) do
      for {parent, id} <- Enum.with_index(parents, 1) do
        parent = if parent && id > 1, do: rem(parent - 1, id - 1) + 1
        %{"id" => id, "name" => "Skill #{id}", "parent_id" => parent}
      end
      |> Graph.new()
    end
  end

  # A profile and a goal over the skills of `graph`.
  defp profile_and_goal(graph) do
    ids = Enum.map(Graph.all(graph), & &1.id)

    gen all levels <- list_of(tuple({member_of(ids), integer(1..5)})),
            targets <- nonempty(list_of(tuple({member_of(ids), integer(1..5)}))) do
      targets = for {id, level} <- Map.new(targets), do: %{skill_id: id, target_level: level}
      {Map.new(levels), targets}
    end
  end

  defp plan do
    gen all graph <- forest(), {levels, targets} <- profile_and_goal(graph) do
      gap = Planner.gap(targets, levels, [], graph)
      {graph, levels, targets, Planner.path(gap.missing, levels, graph)}
    end
  end

  describe "the planner" do
    property "puts every prerequisite before the skills that need it" do
      check all {graph, _levels, _targets, path} <- plan() do
        position = Map.new(path, &{&1.skill_id, &1.position})

        for step <- path,
            ancestor <- Graph.ancestors(step.skill_id, graph),
            Map.has_key?(position, ancestor.id) do
          assert position[ancestor.id] < step.position
        end
      end
    end

    property "covers every target the profile does not reach, once" do
      check all {_graph, levels, targets, path} <- plan() do
        ids = Enum.map(path, & &1.skill_id)
        assert ids == Enum.uniq(ids)

        for %{skill_id: id, target_level: level} <- targets, Map.get(levels, id, 0) < level do
          assert id in ids
        end
      end
    end

    property "numbers the steps in order and only ever raises a level" do
      check all {_graph, _levels, _targets, path} <- plan() do
        assert Enum.map(path, & &1.position) == Enum.to_list(1..length(path)//1)
        assert Enum.all?(path, &(&1.to_level > &1.from_level))
      end
    end
  end

  describe "the graph" do
    property "finds ancestors even in data with parent loops" do
      check all size <- integer(1..15), parents <- list_of(integer(1..size), length: size) do
        graph =
          parents
          |> Enum.with_index(1)
          |> Enum.map(fn {parent, id} ->
            %{"id" => id, "name" => "S#{id}", "parent_id" => parent}
          end)
          |> Graph.new()

        for id <- 1..size do
          ids = id |> Graph.ancestors(graph) |> Enum.map(& &1.id)
          assert ids == Enum.uniq(ids)
          refute id in ids
        end
      end
    end
  end

  describe "the graph-based grade" do
    property "never passes a step, whatever the answer" do
      challenge = %Challenge{
        skill_id: 9,
        level: 3,
        question: "How would you share state between two React components?",
        key_points: ["lift state up", "props", "context"],
        hint: nil
      }

      words = member_of(~w(state props context lift up components parent hooks redux the a))

      check all answer <- one_of([string(:printable), map(list_of(words), &Enum.join(&1, " "))]) do
        verdict = Verdict.from_graph(challenge, answer)
        assert verdict.score in 0..(Verdict.pass_score() - 1)
        assert verdict.outcome in [:failed, :partial]
      end
    end
  end
end
