defmodule Skillpath.Paths.Lesson do
  @moduledoc """
  A lesson the agent wrote for a step (`Skillpath.Coach.Guidance`),
  stored so it opens again at once instead of costing another call. One
  per goal, skill and target level: the lesson builds on the person's
  skills, so it belongs to their goal, and a higher target needs a new
  one. Only agent lessons are stored; the graph version is free to
  rebuild.

  `content` holds the lesson in the agent's answer format and is read
  back through `Guidance.from_answer/1`, so a stored lesson is checked
  like a fresh one.

  Rows are written only by `Skillpath.Paths.save_lesson/3`.
  """

  use Ecto.Schema

  alias Skillpath.Goals.Goal

  schema "step_lessons" do
    field :skill_id, :integer
    field :to_level, :integer
    field :content, :map

    belongs_to :goal, Goal

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}
end
