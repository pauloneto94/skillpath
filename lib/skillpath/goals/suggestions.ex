defmodule Skillpath.Goals.Suggestions do
  @moduledoc """
  Graph-only suggestions: the skills a goal needs, worked out from its
  text without an LLM.

    1. Roles from `Skillpath.Goals.Catalog` named in the title or
       description bring their skill list.
    2. Skills from the graph named in the text are added at
       Intermediate (3), unless a role already asks for more.

  This is the fallback the agent feature degrades to, so it must always
  return a usable answer.
  """

  alias Skillpath.Goals.{Catalog, Goal}
  alias Skillpath.Graph

  @mentioned_level 3

  @type suggestion :: %{
          skill_id: Graph.Skill.id(),
          target_level: pos_integer(),
          source: :catalog | :text,
          reason: String.t()
        }

  @spec from_graph(Goal.t() | map(), Graph.t()) :: [suggestion()]
  def from_graph(%{title: title, description: description}, graph \\ Graph.current()) do
    text = Enum.join([title, description || ""], "\n")

    from_roles =
      for role <- Catalog.match(text), {skill_id, level} <- Catalog.skills(role, graph) do
        %{
          skill_id: skill_id,
          target_level: level,
          source: :catalog,
          reason: "Part of the #{role.name} role"
        }
      end

    from_text =
      for skill <- Graph.mentioned_in(text, graph) do
        %{
          skill_id: skill.id,
          target_level: @mentioned_level,
          source: :text,
          reason: "Named in your goal"
        }
      end

    # A skill both in a role and in the text keeps the role's entry when
    # it asks for a higher level, otherwise the mention.
    (from_roles ++ from_text)
    |> Enum.group_by(& &1.skill_id)
    |> Enum.map(fn {_id, entries} -> Enum.max_by(entries, & &1.target_level) end)
    |> Enum.sort_by(& &1.skill_id)
  end
end
