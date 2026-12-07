defmodule Skillpath.Graph.Skill do
  @moduledoc """
  A node of the skill graph. `parent_id` is `nil` for root skills.
  """

  @enforce_keys [:id, :name]
  defstruct [:id, :name, :parent_id]

  @type id :: pos_integer()
  @type t :: %__MODULE__{id: id(), name: String.t(), parent_id: id() | nil}
end
