defmodule Skillpath.Paths.GapItem do
  @moduledoc """
  One skill between where a person is and where their goal needs them.

    * `kind` — `:target` when the goal asks for the skill itself,
      `:prerequisite` when it is only needed because a target depends on
      it in the graph.
    * `current_level` — 0 when the person does not have the skill.
    * `sources` — where a target requirement came from (catalog, text,
      agent, manual); empty for prerequisites.
    * `required_by` — targets that depend on this skill.
    * `reasons` — human-readable explanations from the requirements.
  """

  @enforce_keys [:skill_id, :kind, :target_level, :current_level]
  defstruct [
    :skill_id,
    :kind,
    :target_level,
    :current_level,
    sources: [],
    required_by: [],
    reasons: []
  ]

  @type kind :: :target | :prerequisite
  @type t :: %__MODULE__{
          skill_id: pos_integer(),
          kind: kind(),
          target_level: 1..5,
          current_level: 0..5,
          sources: [atom()],
          required_by: [pos_integer()],
          reasons: [String.t()]
        }

  @doc "True when the person has the skill, just not at the level needed."
  @spec level_up?(t()) :: boolean()
  def level_up?(%__MODULE__{current_level: current}), do: current > 0
end
