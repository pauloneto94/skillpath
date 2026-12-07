defmodule Skillpath.Coach.Guidance do
  @moduledoc """
  Advice for one step of a learning path: what the step is about, a few
  things to do, and how to tell it is done.

  Built either from the agent's answer (`from_answer/1`, which rejects
  anything incomplete) or from the graph alone (`from_graph/2`).
  """

  alias Skillpath.Graph
  alias Skillpath.Profiles.UserSkill

  @enforce_keys [:summary, :actions, :done_when]
  defstruct @enforce_keys

  @type t :: %__MODULE__{summary: String.t(), actions: [String.t()], done_when: String.t()}

  @max_actions 5
  @max_length 400

  @doc "Guidance from the agent's decoded answer."
  @spec from_answer(map()) :: {:ok, t()} | {:error, :invalid_shape}
  def from_answer(%{"summary" => summary, "actions" => actions, "done_when" => done_when})
      when is_list(actions) do
    actions = for action <- actions, text?(action), do: clip(action)

    if text?(summary) and text?(done_when) and actions != [] do
      {:ok,
       %__MODULE__{
         summary: clip(summary),
         actions: Enum.take(actions, @max_actions),
         done_when: clip(done_when)
       }}
    else
      {:error, :invalid_shape}
    end
  end

  def from_answer(_answer), do: {:error, :invalid_shape}

  @doc """
  Guidance from the graph alone: what the step builds on, what it
  unlocks, and generic actions for the level it aims at.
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
        transfer_names != [] && "Lean on #{join(transfer_names)}: much of it carries over.",
        unlocks != [] && "Finishing it unlocks #{join(Graph.names(unlocks, graph))}."
      ]
      |> Enum.filter(&is_binary/1)
      |> Enum.join(" ")

    %__MODULE__{
      summary: summary,
      actions: actions(name, to) ++ compare_action(name, transfer_names),
      done_when:
        "You would rate yourself #{level(to)} in #{name}, and can point to something you built with it."
    }
  end

  defp start_line(name, 0, _to), do: "#{name} is new to you: start with the fundamentals."

  defp start_line(name, from, to),
    do: "You already use #{name}; this step takes you from #{level(from)} to #{level(to)}."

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

  defp level(0), do: "New"
  defp level(level), do: UserSkill.level_name(level)

  defp join(names), do: Enum.join(names, ", ")

  defp text?(value), do: is_binary(value) and String.trim(value) != ""

  defp clip(text), do: text |> String.trim() |> String.slice(0, @max_length)
end
