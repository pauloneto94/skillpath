defmodule Skillpath.Goals.Catalog do
  @moduledoc """
  A small catalog of common roles and the skills each one needs, read
  from `priv/roles.json` at compile time.

  It is the graph-only way to turn a role goal ("I want to become a
  DevOps engineer") into target skills when the LLM is not available.
  Skills are listed by name in the JSON so the file stays readable;
  `skills/1` resolves them against the graph.
  """

  alias Skillpath.Graph

  @path Path.join([__DIR__, "..", "..", "..", "priv", "roles.json"]) |> Path.expand()
  @external_resource @path

  @roles @path
         |> File.read!()
         |> JSON.decode!()
         |> Enum.map(fn role ->
           %{name: role["name"], aliases: role["aliases"], skills: role["skills"]}
         end)

  @type role :: %{name: String.t(), aliases: [String.t()], skills: %{String.t() => pos_integer()}}

  @spec roles() :: [role()]
  def roles, do: @roles

  @doc "Role names, for suggestions in the goal form."
  @spec names() :: [String.t()]
  def names, do: Enum.map(@roles, & &1.name)

  @doc "Roles whose name or any alias appears as a whole word in `text`."
  @spec match(String.t() | nil) :: [role()]
  def match(nil), do: []

  def match(text) do
    Enum.filter(@roles, fn role ->
      Enum.any?([role.name | role.aliases], &Regex.match?(whole_word(&1), text))
    end)
  end

  @doc "A role's skills as `[{skill_id, target_level}]`."
  @spec skills(role(), Graph.t()) :: [{Graph.Skill.id(), pos_integer()}]
  def skills(role, graph \\ Graph.current()) do
    for {name, level} <- role.skills, {:ok, skill} <- [Graph.fetch_by_name(name, graph)] do
      {skill.id, level}
    end
  end

  defp whole_word(phrase),
    do: Regex.compile!("(?<![\\w-])" <> Regex.escape(phrase) <> "(?![\\w-])", "iu")
end
