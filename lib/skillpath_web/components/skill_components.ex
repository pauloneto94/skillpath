defmodule SkillpathWeb.SkillComponents do
  @moduledoc """
  Components and helpers for showing skills from the graph.
  """

  use Phoenix.Component

  alias Skillpath.Graph
  alias Skillpath.Profiles.UserSkill

  @doc """
  Select options for skills, grouped under their root skill
  ("JavaScript" holds Node.js, React.js, ...). Ids in `exclude` are left out.
  """
  @spec grouped_options(Enumerable.t()) :: [{String.t(), [{String.t(), integer()}]}]
  def grouped_options(exclude \\ []) do
    exclude = MapSet.new(exclude)

    Graph.all()
    |> Enum.reject(&MapSet.member?(exclude, &1.id))
    |> Enum.group_by(&root_name/1)
    |> Enum.sort_by(fn {root, _} -> String.downcase(root) end)
    |> Enum.map(fn {root, skills} -> {root, Enum.map(skills, &{&1.name, &1.id})} end)
  end

  @doc "Level options for a select, from Beginner to Expert."
  @spec level_options() :: [{String.t(), pos_integer()}]
  def level_options do
    UserSkill.levels()
    |> Enum.sort()
    |> Enum.map(fn {level, name} -> {"#{level} · #{name}", level} end)
  end

  @doc ~s(A level's name, with 0, a skill the person does not have yet, as "New".)
  @spec level_label(non_neg_integer()) :: String.t()
  def level_label(0), do: "New"
  def level_label(level), do: UserSkill.level_name(level)

  @doc """
  A count with its noun: `quantity(1, "skill")` is "1 skill",
  `quantity(3, "skill")` is "3 skills".
  """
  @spec quantity(non_neg_integer(), String.t()) :: String.t()
  def quantity(1, noun), do: "1 #{noun}"
  def quantity(n, noun), do: "#{n} #{noun}s"

  @doc "Name of a skill id, or a placeholder for ids no longer in the graph."
  @spec skill_name(integer()) :: String.t()
  def skill_name(id) do
    case Graph.fetch(id) do
      {:ok, skill} -> skill.name
      :error -> "Unknown skill ##{id}"
    end
  end

  @doc "The chain of ancestors of a skill, root first, as text: `JavaScript › Node.js`."
  @spec lineage(integer()) :: String.t() | nil
  def lineage(id) do
    case Graph.ancestors(id) do
      [] -> nil
      ancestors -> ancestors |> Enum.reverse() |> Enum.map_join(" › ", & &1.name)
    end
  end

  attr :level, :integer, required: true
  attr :class, :any, default: nil

  @doc "Five dots, filled up to `level`, with the level name for screen readers."
  def level_meter(assigns) do
    ~H"""
    <span
      class={["inline-flex items-center gap-1", @class]}
      title={UserSkill.level_name(@level)}
      aria-label={"Level #{@level} of 5, #{UserSkill.level_name(@level)}"}
    >
      <span
        :for={n <- 1..5}
        class={[
          "size-2 rounded-full transition-colors",
          if(n <= @level, do: "bg-primary", else: "bg-base-300")
        ]}
      />
    </span>
    """
  end

  defp root_name(skill) do
    case Graph.ancestors(skill.id) do
      [] -> skill.name
      ancestors -> List.last(ancestors).name
    end
  end
end
