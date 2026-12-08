defmodule SkillpathWeb.AgentComponents do
  @moduledoc """
  Pieces shared by everything the agent produces: where a result came
  from, and a button to ask the agent (again).
  """

  use Phoenix.Component

  import SkillpathWeb.CoreComponents, only: [icon: 1]

  attr :id, :string, required: true
  attr :event, :string, required: true
  attr :label, :string, required: true
  attr :rest, :global

  @doc "A quiet button that asks the agent; `phx-value-*` attributes pass through."
  def ask_button(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      phx-click={@event}
      class="btn btn-ghost btn-xs ml-auto text-secondary"
      {@rest}
    >
      <.icon name="hero-sparkles" class="size-3" /> {@label}
    </button>
    """
  end

  @doc """
  The `data-source` value of a result: `"agent"`, `"fallback"`,
  `"loading"` or `"graph"`. Pages style by it and tests look for it.
  """
  @spec source_attr(term()) :: String.t()
  def source_attr(:agent), do: "agent"
  def source_attr({:fallback, _reason}), do: "fallback"
  def source_attr(:loading), do: "loading"
  def source_attr(_status), do: "graph"
end
