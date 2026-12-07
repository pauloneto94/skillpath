defmodule Skillpath.Paths.Step do
  @moduledoc """
  One step of a learning path: take a skill from `from_level` to
  `to_level`.

    * `unlocks` — skills later in the path that depend on this one.
    * `transfer_from` — skills the person already has next to this one in
      the graph (siblings), which make it cheaper to learn: knowing Vue.js
      helps with React.js.
    * `effort` — a rough size from the level jump, minus one when
      something transfers.
  """

  @enforce_keys [:skill_id, :position, :from_level, :to_level, :kind]
  defstruct [
    :skill_id,
    :position,
    :from_level,
    :to_level,
    :kind,
    :effort,
    unlocks: [],
    transfer_from: [],
    reasons: []
  ]

  @type effort :: :small | :medium | :large
  @type t :: %__MODULE__{
          skill_id: pos_integer(),
          position: pos_integer(),
          from_level: 0..5,
          to_level: 1..5,
          kind: :target | :prerequisite,
          effort: effort(),
          unlocks: [pos_integer()],
          transfer_from: [pos_integer()],
          reasons: [String.t()]
        }
end
