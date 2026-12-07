defmodule Skillpath.Paths.Planner do
  @moduledoc """
  Pure planning over the skill graph. No database, no LLM: given the
  same inputs it always gives the same answer, which is what the agent
  feature falls back to.

  ## Gap

  Every target the person has not reached yet pulls in its ancestors in
  the graph as prerequisites (Next.js needs Node.js, which needs
  JavaScript), at `@prerequisite_level`. A skill both targeted and
  needed as a prerequisite keeps the higher level. Skills the person
  removed are left out, but the walk continues past them, so removing
  Node.js from a Next.js goal still keeps JavaScript.

  A skill is in the gap when the person's current level is below the
  level required.

  ## Path

  The path orders the missing skills so that every skill comes after
  the missing ancestors it depends on (a topological order of the graph
  restricted to the gap). Among the skills that are ready at each point,
  it picks:

    1. the one that unlocks the most later steps (foundations first),
    2. then the smallest effort (quick wins keep momentum),
    3. then by name, so the order is stable.

  Effort is the level jump, minus one when the person already knows a
  sibling skill in the graph (knowing Vue.js makes React.js cheaper).
  """

  alias Skillpath.Graph
  alias Skillpath.Paths.{GapItem, Step}

  @prerequisite_level 2
  # A sibling known at least this well counts as transferable experience.
  @transfer_level 2

  @type target :: %{
          required(:skill_id) => pos_integer(),
          required(:target_level) => 1..5,
          optional(:source) => atom(),
          optional(:reason) => String.t() | nil
        }
  @type levels :: %{pos_integer() => 1..5}

  @type gap :: %{missing: [GapItem.t()], covered: [GapItem.t()]}

  @doc """
  Works out the gap for `targets`, given the person's `levels`
  (`%{skill_id => level}`) and the skill ids they `excluded`.

  Returns the `missing` items, deepest prerequisites first, and the
  targets already `covered` by the profile.
  """
  @spec gap([target()], levels(), Enumerable.t(), Graph.t()) :: gap()
  def gap(targets, levels, excluded \\ [], graph \\ Graph.current()) do
    excluded = MapSet.new(excluded)
    targets = Enum.reject(targets, &MapSet.member?(excluded, &1.skill_id))

    requirements =
      targets
      |> Enum.reduce(%{}, &add_target(&2, &1, levels))
      |> add_prerequisites(targets, levels, excluded, graph)

    {missing, covered} =
      requirements
      |> Map.values()
      |> Enum.split_with(&(&1.current_level < &1.target_level))

    %{
      missing: Enum.sort_by(missing, &sort_key(&1, graph)),
      covered: covered |> Enum.filter(&(&1.kind == :target)) |> Enum.sort_by(&sort_key(&1, graph))
    }
  end

  defp add_target(requirements, target, levels) do
    item = %GapItem{
      skill_id: target.skill_id,
      kind: :target,
      target_level: target.target_level,
      current_level: Map.get(levels, target.skill_id, 0),
      sources: List.wrap(Map.get(target, :source)),
      reasons: List.wrap(Map.get(target, :reason))
    }

    Map.update(requirements, target.skill_id, item, &merge(&1, item))
  end

  defp add_prerequisites(requirements, targets, levels, excluded, graph) do
    for target <- targets,
        Map.get(levels, target.skill_id, 0) < target.target_level,
        ancestor <- Graph.ancestors(target.skill_id, graph),
        not MapSet.member?(excluded, ancestor.id),
        reduce: requirements do
      acc ->
        item = %GapItem{
          skill_id: ancestor.id,
          kind: :prerequisite,
          target_level: @prerequisite_level,
          current_level: Map.get(levels, ancestor.id, 0),
          required_by: [target.skill_id]
        }

        Map.update(acc, ancestor.id, item, &merge(&1, item))
    end
  end

  @doc """
  Orders the `missing` items of a gap into a learning path.
  `levels` is the person's `%{skill_id => level}`.
  """
  @spec path([GapItem.t()], levels(), Graph.t()) :: [Step.t()]
  def path(missing, levels, graph \\ Graph.current()) do
    ids = MapSet.new(missing, & &1.skill_id)

    blockers =
      Map.new(missing, fn item ->
        missing_ancestors =
          item.skill_id
          |> Graph.ancestors(graph)
          |> Enum.map(& &1.id)
          |> Enum.filter(&MapSet.member?(ids, &1))

        {item.skill_id, MapSet.new(missing_ancestors)}
      end)

    unlocks =
      Map.new(ids, fn id ->
        {id, for({other, deps} <- blockers, MapSet.member?(deps, id), do: other) |> Enum.sort()}
      end)

    steps = Map.new(missing, &{&1.skill_id, build_step(&1, unlocks, levels, graph)})

    blockers
    |> topological_order(&priority(Map.fetch!(steps, &1), graph))
    |> Enum.with_index(1)
    |> Enum.map(fn {id, position} ->
      %Step{} = step = Map.fetch!(steps, id)
      %Step{step | position: position}
    end)
  end

  # Kahn's algorithm: repeatedly take the best skill with no missing
  # ancestor left, until every skill is placed. The graph is a forest,
  # so there is always a ready skill.
  defp topological_order(blockers, priority, acc \\ [])

  defp topological_order(blockers, _priority, acc) when map_size(blockers) == 0,
    do: Enum.reverse(acc)

  defp topological_order(blockers, priority, acc) do
    next =
      blockers
      |> Enum.filter(fn {_id, deps} -> MapSet.size(deps) == 0 end)
      |> Enum.map(&elem(&1, 0))
      |> Enum.min_by(priority)

    blockers
    |> Map.delete(next)
    |> Map.new(fn {id, deps} -> {id, MapSet.delete(deps, next)} end)
    |> topological_order(priority, [next | acc])
  end

  defp build_step(%GapItem{} = item, unlocks, levels, graph) do
    transfer_from =
      for sibling <- Graph.siblings(item.skill_id, graph),
          Map.get(levels, sibling.id, 0) >= @transfer_level,
          do: sibling.id

    jump = item.target_level - item.current_level
    points = max(jump - if(transfer_from == [], do: 0, else: 1), 1)

    %Step{
      skill_id: item.skill_id,
      position: 0,
      from_level: item.current_level,
      to_level: item.target_level,
      kind: item.kind,
      effort: effort(points),
      unlocks: Map.fetch!(unlocks, item.skill_id),
      transfer_from: transfer_from,
      reasons: item.reasons
    }
  end

  defp effort(1), do: :small
  defp effort(2), do: :medium
  defp effort(_), do: :large

  @effort_rank %{small: 1, medium: 2, large: 3}

  defp priority(%Step{} = step, graph) do
    {-length(step.unlocks), @effort_rank[step.effort],
     String.downcase(Graph.get!(step.skill_id, graph).name)}
  end

  # Two requirements for the same skill: a target beats a prerequisite,
  # the higher level wins, and the explanations add up.
  defp merge(%GapItem{} = a, %GapItem{} = b) do
    %GapItem{
      a
      | kind: if(:target in [a.kind, b.kind], do: :target, else: :prerequisite),
        target_level: max(a.target_level, b.target_level),
        sources: Enum.uniq(a.sources ++ b.sources),
        required_by: Enum.sort(Enum.uniq(a.required_by ++ b.required_by)),
        reasons: Enum.uniq(a.reasons ++ b.reasons)
    }
  end

  defp sort_key(%GapItem{skill_id: id}, graph) do
    {Graph.depth(id, graph), String.downcase(Graph.get!(id, graph).name)}
  end
end
