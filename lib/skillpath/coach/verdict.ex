defmodule Skillpath.Coach.Verdict do
  @moduledoc """
  The grade of an answer to a `Skillpath.Coach.Challenge`.

  The outcome comes from the score alone, by fixed thresholds, so the
  agent cannot answer "passed" with a low score:

    * `:passed` (70 and up) — the step is done
    * `:partial` (40 to 69) — partial credit: one level up, step stays open
    * `:failed` (below 40) — nothing changes; try again

  Built from the agent's answer (`from_answer/1`) or by the graph-based
  check (`from_graph/2`), which only looks for the key points in the
  answer and says so.
  """

  alias Skillpath.Coach.Challenge

  @enforce_keys [:score, :outcome, :feedback]
  defstruct [:score, :outcome, :feedback, strengths: [], gaps: []]

  @type outcome :: :passed | :partial | :failed
  @type t :: %__MODULE__{
          score: 0..100,
          outcome: outcome(),
          feedback: String.t(),
          strengths: [String.t()],
          gaps: [String.t()]
        }

  @pass 70
  @partial 40
  @max_items 4
  @max_length 500
  @min_words 15

  @doc "The outcome for a score."
  @spec outcome(0..100) :: outcome()
  def outcome(score) when score >= @pass, do: :passed
  def outcome(score) when score >= @partial, do: :partial
  def outcome(_score), do: :failed

  @doc "The score needed to pass."
  @spec pass_score() :: pos_integer()
  def pass_score, do: @pass

  @doc "A verdict from the agent's decoded answer."
  @spec from_answer(map()) :: {:ok, t()} | {:error, :invalid_shape}
  def from_answer(%{"score" => score, "feedback" => feedback} = answer)
      when is_integer(score) and score in 0..100 and is_binary(feedback) do
    if String.trim(feedback) == "" do
      {:error, :invalid_shape}
    else
      {:ok,
       %__MODULE__{
         score: score,
         outcome: outcome(score),
         feedback: clip(feedback),
         strengths: texts(answer["strengths"]),
         gaps: texts(answer["gaps"])
       }}
    end
  end

  def from_answer(_answer), do: {:error, :invalid_shape}

  @doc """
  The graph-based check, used when the agent cannot grade: how many key
  points the answer mentions, and whether it is long enough to explain
  anything. It cannot judge whether the answer is right, so it never
  passes a step: its best outcome is partial credit, and its feedback
  says why.
  """
  @spec from_graph(Challenge.t(), String.t()) :: t()
  def from_graph(%Challenge{key_points: points}, answer) do
    text = String.downcase(answer)
    {found, missing} = Enum.split_with(points, &mentions?(text, &1))
    words = answer |> String.split() |> length()

    coverage = length(found) / max(length(points), 1)
    length_factor = min(words / (@min_words * 3), 1.0)
    score = round(coverage * 75 + length_factor * 25)
    score = if words < @min_words, do: min(score, @partial - 1), else: score
    # Naming the key points is not the same as knowing them.
    score = min(score, @pass - 1)

    %__MODULE__{
      score: score,
      outcome: outcome(score),
      feedback:
        "The AI could not grade this, so the graph checked it: your answer mentions " <>
          "#{length(found)} of #{length(points)} key points. This checks coverage, not correctness, " <>
          "so it gives partial credit at most: only the AI can pass a step.",
      strengths: Enum.map(found, &"Mentions #{&1}"),
      gaps: Enum.map(missing, &"Does not mention #{&1}")
    }
  end

  # "test" matches "testing", "maintain" matches "maintainable".
  defp mentions?(text, point), do: String.contains?(text, String.downcase(point))

  defp texts(list) when is_list(list) do
    for(item <- list, is_binary(item), String.trim(item) != "", do: clip(item))
    |> Enum.take(@max_items)
  end

  defp texts(_other), do: []

  defp clip(text), do: text |> String.trim() |> String.slice(0, @max_length)
end
