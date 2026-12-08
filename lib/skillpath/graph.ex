defmodule Skillpath.Graph do
  @moduledoc """
  The skill graph: a forest where each skill may have one parent.

  A parent is treated as a prerequisite of its children (you learn
  JavaScript before Node.js, and Node.js before Next.js).

  The graph is read from `priv/skills.json` once, when the application
  starts, and kept in `:persistent_term` because it never changes at
  runtime. Every function takes the graph as an optional last argument,
  so tests can build small graphs with `new/1` instead of relying on the
  global one.
  """

  alias Skillpath.Graph.Skill

  @enforce_keys [:skills, :children, :patterns]
  defstruct [:skills, :children, :patterns]

  @type t :: %__MODULE__{
          skills: %{Skill.id() => Skill.t()},
          children: %{Skill.id() => [Skill.id()]},
          patterns: [{Skill.id(), Regex.t()}]
        }

  @persistent_key {__MODULE__, :graph}

  ## Loading

  @doc """
  Builds a graph from decoded JSON entries (maps with `"id"`, `"name"`
  and `"parent_id"`) or from `Skill` structs.

  Entries may reference a parent that appears later in the list. A
  `parent_id` that is not in the graph is dropped, so the skill becomes
  a root instead of hanging off a missing node. The whole-word patterns
  used by `mentioned_in/2` are compiled here, once per graph.
  """
  @spec new([map() | Skill.t()]) :: t()
  def new(entries) do
    skills = entries |> Enum.map(&to_skill/1) |> Map.new(&{&1.id, &1})
    skills = Map.new(skills, fn {id, skill} -> {id, drop_unknown_parent(skill, skills)} end)

    children =
      skills
      |> Map.values()
      |> Enum.reject(&is_nil(&1.parent_id))
      |> Enum.group_by(& &1.parent_id, & &1.id)

    patterns =
      skills
      |> Map.values()
      |> Enum.sort_by(&String.downcase(&1.name))
      |> Enum.map(&{&1.id, whole_word(&1.name)})

    %__MODULE__{skills: skills, children: children, patterns: patterns}
  end

  @doc "Reads and decodes a skills JSON file into a graph."
  @spec load_file!(Path.t()) :: t()
  def load_file!(path) do
    path
    |> File.read!()
    |> JSON.decode!()
    |> new()
  end

  @doc """
  Loads `priv/skills.json` into `:persistent_term`. Called once from
  `Skillpath.Application.start/2`.
  """
  @spec load!() :: :ok
  def load! do
    graph = load_file!(Application.app_dir(:skillpath, "priv/skills.json"))
    :persistent_term.put(@persistent_key, graph)
  end

  @doc "The graph loaded at application start."
  @spec current() :: t()
  def current, do: :persistent_term.get(@persistent_key)

  ## Lookups

  @doc "All skills, sorted by name."
  @spec all(t()) :: [Skill.t()]
  def all(graph \\ current()) do
    graph.skills |> Map.values() |> Enum.sort_by(&String.downcase(&1.name))
  end

  @spec fetch(Skill.id(), t()) :: {:ok, Skill.t()} | :error
  def fetch(id, graph \\ current()), do: Map.fetch(graph.skills, id)

  @spec get!(Skill.id(), t()) :: Skill.t()
  def get!(id, graph \\ current()), do: Map.fetch!(graph.skills, id)

  @doc "Finds a skill by its exact name, ignoring case."
  @spec fetch_by_name(String.t(), t()) :: {:ok, Skill.t()} | :error
  def fetch_by_name(name, graph \\ current()) do
    needle = String.downcase(name)

    case Enum.find(Map.values(graph.skills), &(String.downcase(&1.name) == needle)) do
      nil -> :error
      skill -> {:ok, skill}
    end
  end

  @spec member?(term(), t()) :: boolean()
  def member?(id, graph \\ current()), do: Map.has_key?(graph.skills, id)

  @doc "Skill names for a list of ids, skipping ids that are not in the graph."
  @spec names([Skill.id()], t()) :: [String.t()]
  def names(ids, graph \\ current()) do
    for id <- ids, {:ok, skill} <- [fetch(id, graph)], do: skill.name
  end

  ## Structure

  @doc """
  Ancestors of a skill, nearest first: `ancestors(Next.js)` is
  `[Node.js, JavaScript]`. A parent loop in the data stops the walk
  instead of recursing forever.
  """
  @spec ancestors(Skill.id(), t()) :: [Skill.t()]
  def ancestors(id, graph \\ current()), do: ancestors(id, graph, MapSet.new([id]))

  defp ancestors(id, graph, seen) do
    with {:ok, %Skill{parent_id: parent_id}} when not is_nil(parent_id) <- fetch(id, graph),
         false <- MapSet.member?(seen, parent_id) do
      [get!(parent_id, graph) | ancestors(parent_id, graph, MapSet.put(seen, parent_id))]
    else
      _root_missing_or_loop -> []
    end
  end

  @doc "Direct children of a skill, sorted by name, case-insensitive."
  @spec children(Skill.id(), t()) :: [Skill.t()]
  def children(id, graph \\ current()) do
    graph.children
    |> Map.get(id, [])
    |> Enum.map(&get!(&1, graph))
    |> Enum.sort_by(&String.downcase(&1.name))
  end

  @doc "Skills that share the parent of `id`, excluding `id`. Roots have no siblings."
  @spec siblings(Skill.id(), t()) :: [Skill.t()]
  def siblings(id, graph \\ current()) do
    case fetch(id, graph) do
      {:ok, %Skill{parent_id: nil}} ->
        []

      {:ok, %Skill{parent_id: parent_id}} ->
        parent_id |> children(graph) |> Enum.reject(&(&1.id == id))

      :error ->
        []
    end
  end

  @doc "Number of ancestors: 0 for a root."
  @spec depth(Skill.id(), t()) :: non_neg_integer()
  def depth(id, graph \\ current()), do: id |> ancestors(graph) |> length()

  ## Search

  @doc "Skills whose name contains `query`, case-insensitive. Exact matches come first."
  @spec search(String.t(), t()) :: [Skill.t()]
  def search(query, graph \\ current()) do
    case query |> String.trim() |> String.downcase() do
      "" ->
        []

      needle ->
        graph
        |> all()
        |> Enum.filter(&String.contains?(String.downcase(&1.name), needle))
        |> Enum.sort_by(&{String.downcase(&1.name) != needle, String.length(&1.name)})
    end
  end

  @doc """
  Skills named in free text, matched as whole words, case-insensitive.

  "I want to ship a Next.js app on AWS" mentions Next.js and AWS, but
  not Java (inside "JavaScript") or "Go" inside "Google". This is the
  graph-only fallback for turning a goal description into skills when
  the LLM is not available.
  """
  @spec mentioned_in(String.t(), t()) :: [Skill.t()]
  def mentioned_in(text, graph \\ current()) do
    for {id, pattern} <- graph.patterns, Regex.match?(pattern, text), do: get!(id, graph)
  end

  defp whole_word(name) do
    Regex.compile!("(?<![\\w.#+])" <> Regex.escape(name) <> "(?![\\w#+]|\\.\\w)", "iu")
  end

  defp drop_unknown_parent(%Skill{parent_id: parent_id} = skill, skills) do
    if Map.has_key?(skills, parent_id), do: skill, else: %{skill | parent_id: nil}
  end

  defp to_skill(%Skill{} = skill), do: skill

  defp to_skill(%{"id" => id, "name" => name} = entry) do
    %Skill{id: id, name: name, parent_id: entry["parent_id"]}
  end
end
