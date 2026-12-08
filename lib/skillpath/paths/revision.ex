defmodule Skillpath.Paths.Revision do
  @moduledoc """
  A record of how the learning path changed and why.

    * `added` / `removed` — open steps that entered or left the path
    * `completed` — steps that became done in this change
    * `retired` — done steps the goal no longer needs
    * `kept_done` — done steps carried over unchanged
    * `reordered` — the remaining steps kept their skills but changed order
  """

  use Ecto.Schema

  alias Skillpath.Goals.Goal

  @causes ~w(created goal_changed gap_edited profile_changed step_completed agent_suggested
               step_proven partial_credit)a

  schema "path_revisions" do
    field :number, :integer
    field :cause, Ecto.Enum, values: @causes
    field :added, {:array, :integer}, default: []
    field :removed, {:array, :integer}, default: []
    field :completed, {:array, :integer}, default: []
    field :retired, {:array, :integer}, default: []
    field :kept_done, {:array, :integer}, default: []
    field :reordered, :boolean, default: false

    belongs_to :goal, Goal

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @type cause ::
          :created
          | :goal_changed
          | :gap_edited
          | :profile_changed
          | :step_completed
          | :agent_suggested
          | :step_proven
          | :partial_credit
  @type t :: %__MODULE__{}

  @spec causes() :: [cause()]
  def causes, do: @causes
end
