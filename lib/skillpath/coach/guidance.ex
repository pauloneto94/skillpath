defmodule Skillpath.Coach.Guidance do
  @moduledoc """
  A short lesson for one step of a learning path, written for the
  person: what the skill is and why it matters, how it relates to what
  they already know, the key ideas with an example each, a worked
  walkthrough, common mistakes, a practice exercise, a plan and how to
  tell the step is done.

  Built either from the agent's answer (`from_answer/1`, which rejects a
  lesson without its core: overview, at least two key ideas, an
  exercise and a finish line) or from the graph alone (`from_graph/2`),
  which can only point at the parts of the skill, not teach them.
  """

  alias Skillpath.Coach.Guidance.Concept
  alias Skillpath.Graph
  alias Skillpath.Profiles.UserSkill

  @enforce_keys [:summary, :concepts, :exercise, :done_when]
  defstruct [
    :summary,
    :exercise,
    :done_when,
    bridge: "",
    concepts: [],
    walkthrough: [],
    pitfalls: [],
    actions: [],
    resources: []
  ]

  @type t :: %__MODULE__{
          summary: String.t(),
          bridge: String.t(),
          concepts: [Concept.t()],
          walkthrough: [String.t()],
          pitfalls: [String.t()],
          exercise: String.t(),
          actions: [String.t()],
          resources: [String.t()],
          done_when: String.t()
        }

  @max_items 6
  @max_text 900
  @max_example 1_500

  @doc "A lesson from the agent's decoded answer."
  @spec from_answer(map()) :: {:ok, t()} | {:error, :invalid_shape}
  def from_answer(%{} = answer) do
    concepts = answer |> Map.get("concepts") |> list() |> Enum.flat_map(&concept/1)

    lesson = %__MODULE__{
      summary: text(answer["summary"]),
      bridge: text(answer["bridge"]),
      concepts: Enum.take(concepts, @max_items),
      walkthrough: texts(answer["walkthrough"]),
      pitfalls: texts(answer["pitfalls"]),
      exercise: text(answer["exercise"]),
      actions: texts(answer["actions"]),
      resources: texts(answer["resources"]),
      done_when: text(answer["done_when"])
    }

    if lesson.summary != "" and length(lesson.concepts) >= 2 and lesson.exercise != "" and
         lesson.done_when != "" do
      {:ok, lesson}
    else
      {:error, :invalid_shape}
    end
  end

  def from_answer(_answer), do: {:error, :invalid_shape}

  @doc "The lesson in the agent's answer format, so `from_answer/1` reads it back."
  @spec to_answer(t()) :: map()
  def to_answer(%__MODULE__{} = lesson) do
    %{
      "summary" => lesson.summary,
      "bridge" => lesson.bridge,
      "concepts" =>
        Enum.map(lesson.concepts, fn %Concept{} = c ->
          %{
            "name" => c.name,
            "explanation" => c.explanation,
            "example" => c.example,
            "example_is_code" => c.code?
          }
        end),
      "walkthrough" => lesson.walkthrough,
      "pitfalls" => lesson.pitfalls,
      "exercise" => lesson.exercise,
      "actions" => lesson.actions,
      "resources" => lesson.resources,
      "done_when" => lesson.done_when
    }
  end

  @doc """
  A lesson from the graph alone: what the step builds on and unlocks,
  the sub-skills to cover, and a generic plan for the target level.
  """
  @spec from_graph(map(), Graph.t()) :: t()
  def from_graph(step, graph \\ Graph.current()) do
    %{skill_id: id, from_level: from, to_level: to, transfer_from: transfer, unlocks: unlocks} =
      step

    name = Graph.get!(id, graph).name
    transfer_names = Graph.names(transfer, graph)

    summary =
      [
        start_line(name, from, to),
        unlocks != [] && "Finishing it unlocks #{join(Graph.names(unlocks, graph))}."
      ]
      |> Enum.filter(&is_binary/1)
      |> Enum.join(" ")

    %__MODULE__{
      summary: summary,
      bridge:
        if(transfer_names != [],
          do: "Lean on #{join(transfer_names)}: much of it carries over to #{name}.",
          else: ""
        ),
      concepts: graph_concepts(id, name, graph),
      exercise: exercise(name, to),
      actions: actions(name, to) ++ compare_action(name, transfer_names),
      done_when:
        "You would rate yourself #{level(to)} in #{name}, and can point to something you built with it."
    }
  end

  defp graph_concepts(id, name, graph) do
    case Graph.children(id, graph) do
      [] ->
        []

      children ->
        for child <- Enum.take(children, 4) do
          %Concept{
            name: child.name,
            explanation:
              "Part of #{name} in the skill graph. Learn what it is for, then try it in a small example."
          }
        end
    end
  end

  defp start_line(name, 0, _to), do: "#{name} is new to you: start with the fundamentals."

  defp start_line(name, from, to),
    do: "You already use #{name}; this step takes you from #{level(from)} to #{level(to)}."

  defp exercise(name, to) when to <= 2,
    do: "Build the smallest thing that uses #{name} end to end, and explain each part out loud."

  defp exercise(name, 3),
    do: "Add #{name} to a small project of your own, and handle one error case on purpose."

  defp exercise(name, _to),
    do: "Take a piece of real work that uses #{name}, find one weakness and fix it."

  defp actions(name, to) when to <= 2 do
    [
      "Work through an introductory tutorial on #{name}.",
      "Build a small exercise that uses #{name} end to end."
    ]
  end

  defp actions(name, 3) do
    [
      "Use #{name} in a small project of your own.",
      "Read the official documentation for the parts you used."
    ]
  end

  defp actions(name, _to) do
    [
      "Use #{name} in real work and ask someone more experienced to review it.",
      "Study how #{name} behaves under load, on failure and at the edges."
    ]
  end

  defp compare_action(_name, []), do: []

  defp compare_action(name, [known | _]),
    do: ["Write down what #{known} and #{name} do differently."]

  defp concept(%{"name" => name, "explanation" => explanation} = raw) do
    example = raw |> Map.get("example") |> clip(@max_example, trim: false)

    if text?(name) and text?(explanation) do
      [
        %Concept{
          name: text(name),
          explanation: text(explanation),
          example: String.trim(example, "\n"),
          code?: raw["example_is_code"] == true and String.trim(example) != ""
        }
      ]
    else
      []
    end
  end

  defp concept(_raw), do: []

  defp level(0), do: "New"
  defp level(level), do: UserSkill.level_name(level)

  defp join(names), do: Enum.join(names, ", ")

  defp list(value) when is_list(value), do: value
  defp list(_value), do: []

  defp texts(value),
    do: value |> list() |> Enum.filter(&text?/1) |> Enum.map(&text/1) |> Enum.take(@max_items)

  defp text(value), do: clip(value, @max_text, trim: true)

  defp text?(value), do: is_binary(value) and String.trim(value) != ""

  defp clip(value, max, trim: trim?) when is_binary(value) do
    value = if trim?, do: String.trim(value), else: value
    String.slice(value, 0, max)
  end

  defp clip(_value, _max, _opts), do: ""
end
