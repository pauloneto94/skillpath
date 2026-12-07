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
  """

  alias Skillpath.Graph
  alias Skillpath.Paths.GapItem

  @prerequisite_level 2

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
