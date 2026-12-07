defmodule Skillpath.Coach do
  @moduledoc """
  The agent feature: a language model reads the goal and the path, and
  the graph checks what it says.

    * `suggest_skills/2` — the skills a goal needs, from its free text
    * `guide_step/3` — advice for one step, related to what the person
      already knows

  Both always return something usable, and say where it came from:

      {:ok, value, :agent}
      {:ok, value, {:fallback, reason}}

  The fallback is the graph-based result the app shows without an LLM.
  It is used when the call fails (no key, timeout, HTTP error, refusal)
  and when the answer cannot be trusted (invalid JSON, wrong fields,
  skill ids that are not in the graph).
  """

  require Logger

  alias Skillpath.Coach.Guidance
  alias Skillpath.Goals.Suggestions
  alias Skillpath.Graph
  alias Skillpath.LLM
  alias Skillpath.Profiles.UserSkill

  @type reason :: LLM.error() | :invalid_shape | :no_valid_skills
  @type source :: :agent | {:fallback, reason()}

  @max_skills 12
  @max_reason 200

  ## Skills for a goal

  @doc """
  Suggests the skills a goal needs.

  The agent's suggestions are checked against the graph: unknown ids
  and levels outside 1–5 are dropped. Graph suggestions the agent did
  not mention are kept, so the agent adds and re-weighs but never loses
  what the graph already found.

  Options: `:graph`, and `:llm` (options for `Skillpath.LLM.complete/2`).
  """
  @spec suggest_skills(map(), keyword()) :: {:ok, [Suggestions.suggestion()], source()}
  def suggest_skills(%{title: _, description: _} = goal, opts \\ []) do
    graph = Keyword.get_lazy(opts, :graph, &Graph.current/0)
    from_graph = Suggestions.from_graph(goal, graph)

    with {:ok, answer} <- LLM.complete(skills_request(goal, graph), Keyword.get(opts, :llm, [])),
         {:ok, entries} <- fetch_list(answer, "skills"),
         [_ | _] = suggestions <- valid_suggestions(entries, graph) do
      {:ok, merge(suggestions, from_graph), :agent}
    else
      [] -> fallback(from_graph, :no_valid_skills)
      {:error, reason} -> fallback(from_graph, reason)
    end
  end

  defp skills_request(goal, graph) do
    ids = graph |> Graph.all() |> Enum.map(& &1.id)

    %{
      system: """
      You map a person's goal to skills from a fixed skill graph.
      Use only skill ids from the list you are given.
      Levels: 1 Beginner, 2 Basic, 3 Intermediate, 4 Advanced, 5 Expert.
      Pick the 3 to #{@max_skills} skills the goal needs most, each at the level the goal needs.
      For each, give a reason of at most 15 words, written to the person.
      """,
      prompt: """
      Goal kind: #{Map.get(goal, :kind, "unspecified")}
      Goal: #{goal.title}
      Description: #{goal.description || "none"}

      Skill graph (id: name, under its parent):
      #{skill_list(graph)}
      """,
      schema: %{
        type: "object",
        properties: %{
          skills: %{
            type: "array",
            items: %{
              type: "object",
              properties: %{
                skill_id: %{type: "integer", enum: ids},
                target_level: %{type: "integer", enum: [1, 2, 3, 4, 5]},
                reason: %{type: "string"}
              },
              required: ["skill_id", "target_level", "reason"],
              additionalProperties: false
            }
          }
        },
        required: ["skills"],
        additionalProperties: false
      }
    }
  end

  defp skill_list(graph) do
    graph
    |> Graph.all()
    |> Enum.map_join("\n", fn skill ->
      case skill.parent_id && Graph.fetch(skill.parent_id, graph) do
        {:ok, parent} -> "#{skill.id}: #{skill.name} (under #{parent.name})"
        _ -> "#{skill.id}: #{skill.name}"
      end
    end)
  end

  # Structured outputs already constrain ids and levels; this check is
  # what makes a misbehaving model harmless anyway.
  defp valid_suggestions(entries, graph) do
    valid =
      entries
      |> Enum.flat_map(&to_suggestion(&1, graph))
      |> Enum.uniq_by(& &1.skill_id)
      |> Enum.take(@max_skills)

    dropped = length(entries) - length(valid)
    if dropped > 0, do: Logger.info("Coach dropped #{dropped} invalid skill suggestion(s)")
    valid
  end

  defp to_suggestion(%{"skill_id" => id, "target_level" => level} = entry, graph)
       when is_integer(id) and level in 1..5 do
    if Graph.member?(id, graph) do
      [%{skill_id: id, target_level: level, source: :agent, reason: agent_reason(entry)}]
    else
      []
    end
  end

  defp to_suggestion(_entry, _graph), do: []

  defp agent_reason(%{"reason" => reason}) when is_binary(reason) and reason != "",
    do: reason |> String.trim() |> String.slice(0, @max_reason)

  defp agent_reason(_entry), do: "Suggested by the AI"

  defp merge(from_agent, from_graph) do
    agent_ids = MapSet.new(from_agent, & &1.skill_id)

    (from_agent ++ Enum.reject(from_graph, &MapSet.member?(agent_ids, &1.skill_id)))
    |> Enum.sort_by(& &1.skill_id)
  end

  ## Guidance for a step

  @doc """
  Advice for one step of the path. `levels` is the person's profile as
  `%{skill_id => level}`, so the advice can build on what they know.

  Options: `:graph`, and `:llm` (options for `Skillpath.LLM.complete/2`).
  """
  @spec guide_step(map(), %{integer() => pos_integer()}, keyword()) ::
          {:ok, Guidance.t(), source()}
  def guide_step(step, levels, opts \\ []) do
    graph = Keyword.get_lazy(opts, :graph, &Graph.current/0)
    request = guidance_request(step, levels, graph)

    with {:ok, answer} <- LLM.complete(request, Keyword.get(opts, :llm, [])),
         {:ok, guidance} <- Guidance.from_answer(answer) do
      {:ok, guidance, :agent}
    else
      {:error, reason} -> fallback(Guidance.from_graph(step, graph), reason)
    end
  end

  defp guidance_request(step, levels, graph) do
    name = Graph.get!(step.skill_id, graph).name

    known =
      levels
      |> Enum.filter(fn {id, _level} -> Graph.member?(id, graph) end)
      |> Enum.sort_by(fn {_id, level} -> -level end)
      |> Enum.take(10)
      |> Enum.map_join(", ", fn {id, level} ->
        "#{Graph.get!(id, graph).name} (#{UserSkill.level_name(level)})"
      end)

    %{
      system: """
      You are a learning coach. Give short, concrete advice for one step of a learning path.
      Relate the step to skills the person already knows when that helps.
      Do not name paid courses or links. Plain text, no markdown.
      """,
      prompt: """
      Step: take #{name} from #{level_text(step.from_level)} to #{level_text(step.to_level)}.
      Skills the person has: #{if known == "", do: "none yet", else: known}
      Builds on: #{names_or_none(step.transfer_from, graph)}
      Unlocks later in the path: #{names_or_none(step.unlocks, graph)}

      Answer with a summary of at most two sentences, two to four actions,
      and one sentence saying how the person will know the step is done.
      """,
      schema: %{
        type: "object",
        properties: %{
          summary: %{type: "string"},
          actions: %{type: "array", items: %{type: "string"}},
          done_when: %{type: "string"}
        },
        required: ["summary", "actions", "done_when"],
        additionalProperties: false
      }
    }
  end

  defp level_text(0), do: "not knowing it"
  defp level_text(level), do: "#{UserSkill.level_name(level)} (#{level})"

  defp names_or_none([], _graph), do: "nothing"
  defp names_or_none(ids, graph), do: ids |> Graph.names(graph) |> Enum.join(", ")

  ## Helpers

  defp fetch_list(answer, key) do
    case answer do
      %{^key => list} when is_list(list) -> {:ok, list}
      _ -> {:error, :invalid_shape}
    end
  end

  defp fallback(value, reason) do
    Logger.info("Coach fell back to the graph: #{inspect(reason)}")
    {:ok, value, {:fallback, reason}}
  end
end
