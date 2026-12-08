defmodule Skillpath.Paths.Check do
  @moduledoc """
  One attempt at proving a step: the question, the score and who graded
  it (`:agent`, or `:graph` with the reason the agent could not).

  The answer itself is not stored: it is the person's own text and only
  matters for the grade.

  Rows are written only by `Skillpath.Paths.record_check/5`.
  """

  use Ecto.Schema

  alias Skillpath.Goals.Goal

  schema "step_checks" do
    field :skill_id, :integer
    field :to_level, :integer
    field :question, :string
    field :score, :integer
    field :outcome, Ecto.Enum, values: [:passed, :partial, :failed]
    field :feedback, :string
    field :graded_by, Ecto.Enum, values: [:agent, :graph]
    field :fallback_reason, :string

    belongs_to :goal, Goal

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @type t :: %__MODULE__{}
end
