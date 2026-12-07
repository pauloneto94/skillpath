defmodule SkillpathWeb.GoalComponents do
  @moduledoc """
  Components for a person's goal and the gap analysis.
  """

  use Phoenix.Component

  import SkillpathWeb.CoreComponents, only: [icon: 1]
  import SkillpathWeb.SkillComponents

  alias Skillpath.Paths.GapItem
  alias Skillpath.Profiles.UserSkill

  @kind_labels %{role: "Role", project: "Project", stack: "New stack"}

  @doc "Select options for the goal kind."
  def kind_options, do: Enum.map([:role, :project, :stack], &{@kind_labels[&1], &1})

  attr :goal, :map, required: true

  @doc "The goal as text, with its kind."
  def goal_summary(assigns) do
    assigns = assign(assigns, :kind_label, @kind_labels[assigns.goal.kind])

    ~H"""
    <div class="space-y-1">
      <span class="badge badge-primary badge-soft">{@kind_label}</span>
      <p id="goal-title" class="text-xl font-semibold">{@goal.title}</p>
      <p :if={@goal.description} class="whitespace-pre-line text-sm text-base-content/70">
        {@goal.description}
      </p>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :item, GapItem, required: true

  @doc "A row of the gap: the skill, why it is needed and the level jump."
  def gap_row(assigns) do
    ~H"""
    <li id={@id} class="flex items-start justify-between gap-3 p-4">
      <div class="min-w-0 space-y-1">
        <div class="flex flex-wrap items-center gap-2">
          <p class="font-medium">{skill_name(@item.skill_id)}</p>
          <.kind_badge item={@item} />
          <.source_badge :for={source <- @item.sources} source={source} />
        </div>
        <p class="text-sm text-base-content/70">
          {level_label(@item.current_level)}
          <.icon name="hero-arrow-long-right" class="size-4 align-middle" />
          {level_label(@item.target_level)}
        </p>
        <p :if={@item.required_by != []} class="text-xs text-base-content/60">
          Needed before {Enum.map_join(@item.required_by, ", ", &skill_name/1)}
        </p>
        <p :for={reason <- @item.reasons} class="text-xs text-base-content/60">{reason}</p>
      </div>
      <button
        type="button"
        id={"exclude-#{@item.skill_id}"}
        phx-click="exclude_skill"
        phx-value-skill_id={@item.skill_id}
        class="btn btn-ghost btn-sm btn-square shrink-0"
        aria-label={"Remove #{skill_name(@item.skill_id)} from the gap"}
        title="Remove from the gap"
      >
        <.icon name="hero-x-mark" class="size-4" />
      </button>
    </li>
    """
  end

  attr :item, GapItem, required: true

  defp kind_badge(%{item: %GapItem{kind: :target}} = assigns) do
    ~H"""
    <span class={[
      "badge badge-sm",
      if(GapItem.level_up?(@item), do: "badge-warning badge-soft", else: "badge-info badge-soft")
    ]}>
      {if GapItem.level_up?(@item), do: "Level up", else: "New skill"}
    </span>
    """
  end

  defp kind_badge(assigns) do
    ~H"""
    <span class="badge badge-sm badge-ghost">Prerequisite</span>
    """
  end

  attr :source, :atom, required: true

  @doc "Where a requirement came from."
  def source_badge(assigns) do
    ~H"""
    <span class={["badge badge-sm badge-outline", @source == :agent && "badge-secondary"]}>
      <.icon :if={@source == :agent} name="hero-sparkles" class="size-3" />
      {source_label(@source)}
    </span>
    """
  end

  defp source_label(:catalog), do: "Role"
  defp source_label(:text), do: "Your goal"
  defp source_label(:agent), do: "AI"
  defp source_label(:manual), do: "Added by you"
  defp source_label(:prerequisite), do: "Prerequisite"

  defp level_label(0), do: "New"
  defp level_label(level), do: UserSkill.level_name(level)
end
