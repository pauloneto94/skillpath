defmodule Skillpath.Paths.PathStep do
  @moduledoc """
  A stored step of a person's learning path.

  Statuses:

    * `:active` — the next step to work on (at most one per path)
    * `:pending` — later steps
    * `:done` — reached: the profile shows the target level
    * `:retired` — done earlier, but the current goal no longer needs it;
      kept as history, shown outside the active path

  Rows are written only by `Skillpath.Paths`, so there is no changeset
  for user input.
  """

  use Ecto.Schema

  alias Skillpath.Goals.Goal

  @statuses ~w(pending active done retired)a

  schema "path_steps" do
    field :skill_id, :integer
    field :position, :integer
    field :from_level, :integer
    field :to_level, :integer
    field :kind, Ecto.Enum, values: [:target, :prerequisite]
    field :effort, Ecto.Enum, values: [:small, :medium, :large]
    field :status, Ecto.Enum, values: @statuses
    field :unlocks, {:array, :integer}, default: []
    field :transfer_from, {:array, :integer}, default: []
    field :reasons, {:array, :string}, default: []
    field :completed_at, :utc_datetime

    belongs_to :goal, Goal

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}

  @doc "Still to do: `:pending` or `:active`."
  @spec open?(t()) :: boolean()
  def open?(%__MODULE__{status: status}), do: status in [:pending, :active]
end
