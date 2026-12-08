defmodule Skillpath.Coach.Guidance.Concept do
  @moduledoc "One key idea of a lesson (`Skillpath.Coach.Guidance`), with an example."

  @enforce_keys [:name, :explanation]
  defstruct [:name, :explanation, example: "", code?: false]

  @type t :: %__MODULE__{
          name: String.t(),
          explanation: String.t(),
          example: String.t(),
          code?: boolean()
        }
end
