defmodule Skillpath.Coach.Challenge do
  @moduledoc """
  A short check for one step of the path: a question the person answers
  in their own words, and the key points a good answer covers.

  The key points are the grading rubric. They stay hidden until the
  answer is graded, so the person cannot copy them.

  Built from the agent's answer (`from_answer/2`, which rejects anything
  incomplete) or from the graph alone (`from_graph/2`).
  """

  alias Skillpath.Graph
  alias Skillpath.Profiles.UserSkill

  @enforce_keys [:skill_id, :level, :question, :key_points]
  defstruct [:skill_id, :level, :question, :key_points, :hint]

  @type t :: %__MODULE__{
          skill_id: pos_integer(),
          level: 1..5,
          question: String.t(),
          key_points: [String.t()],
          hint: String.t() | nil
        }

  @max_points 5
  @max_length 500
  # A question sets up a scenario, so it gets more room than a key point;
  # a cut question cannot be answered.
  @max_question 1_500

  @doc "A challenge from the agent's decoded answer, for `step`."
  @spec from_answer(map(), map()) :: {:ok, t()} | {:error, :invalid_shape}
  def from_answer(%{"question" => question, "key_points" => points} = answer, step)
      when is_list(points) do
    points = for point <- points, text?(point), do: clip(point)

    if text?(question) and length(points) >= 2 do
      {:ok,
       %__MODULE__{
         skill_id: step.skill_id,
         level: step.to_level,
         question: clip(question, @max_question),
         key_points: Enum.take(points, @max_points),
         hint: if(text?(answer["hint"]), do: clip(answer["hint"]))
       }}
    else
      {:error, :invalid_shape}
    end
  end

  def from_answer(_answer, _step), do: {:error, :invalid_shape}

  @doc """
  A challenge from the graph alone. The question depends on the target
  level, and the key points are the skill and its sub-skills, so the
  graph-based grade can look for them in the answer.
  """
  @spec from_graph(map(), Graph.t()) :: t()
  def from_graph(%{skill_id: id, to_level: level}, graph \\ Graph.current()) do
    name = Graph.get!(id, graph).name
    parts = id |> Graph.children(graph) |> Enum.map(& &1.name) |> Enum.take(3)

    %__MODULE__{
      skill_id: id,
      level: level,
      question: question(name, level),
      key_points: [name | parts] ++ level_points(level),
      hint:
        "Aim for #{UserSkill.level_name(level)}: be concrete, " <>
          "and name the parts of #{name} you would use."
    }
  end

  defp question(name, level) when level <= 2,
    do: "What is #{name} for? Walk through a small example you could build with it."

  defp question(name, 3),
    do:
      "How would you use #{name} in a real project? Name the parts you would use, " <>
        "one mistake to avoid, and how you would test it."

  defp question(name, _level),
    do:
      "Describe a hard problem you would solve with #{name}: the design choices, " <>
        "the trade-offs, and how you would keep it maintainable."

  defp level_points(level) when level <= 2, do: ["example"]
  defp level_points(3), do: ["mistake", "test"]
  defp level_points(_level), do: ["trade-off", "maintain"]

  defp text?(value), do: is_binary(value) and String.trim(value) != ""
  defp clip(text, max \\ @max_length), do: text |> String.trim() |> String.slice(0, max)
end
