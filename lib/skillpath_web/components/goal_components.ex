defmodule SkillpathWeb.GoalComponents do
  @moduledoc """
  A person's goal and the gap analysis, and the Goal tab that holds them.
  """

  use Phoenix.Component

  import SkillpathWeb.AgentComponents
  import SkillpathWeb.CoreComponents, only: [button: 1, icon: 1, input: 1]
  import SkillpathWeb.SkillComponents

  alias Skillpath.Goals
  alias Skillpath.Goals.Goal
  alias Skillpath.LLM
  alias Skillpath.Paths.GapItem

  @kind_labels %{role: "Role", project: "Project", stack: "New stack"}

  @title_placeholders %{
    role: "Pick a role, e.g. DevOps engineer",
    project: "What you want to build, e.g. a Next.js app on AWS",
    stack: "The stack to learn, e.g. Elixir or Kubernetes"
  }

  # The kind in the form is an atom from the goal, or a string from a
  # change event before it is saved.
  defp kind(form) do
    case form[:kind].value do
      kind when is_atom(kind) and not is_nil(kind) -> kind
      text -> Enum.find(Goal.kinds(), :role, &(Atom.to_string(&1) == text))
    end
  end

  defp title_placeholder(kind), do: Map.fetch!(@title_placeholders, kind)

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

  attr :id, :string, default: "agent-skills", doc: "DOM id; inner ids get it as a prefix"

  attr :status, :any,
    required: true,
    doc: "`:graph`, `:loading`, `:agent` or `{:fallback, reason}`"

  @doc """
  Where the goal's skills came from: the agent, or the graph when the
  agent was not asked or could not answer. Offers to ask (again).
  """
  def agent_status(assigns) do
    assigns = assign(assigns, :ask_id, ask_id(assigns.id))

    ~H"""
    <div
      id={@id}
      data-source={source_attr(@status)}
      role="status"
      aria-live="polite"
      class="flex flex-wrap items-center gap-2 rounded-xl border border-base-300 bg-base-100 px-4 py-3 text-sm"
    >
      <%= case @status do %>
        <% :loading -> %>
          <span class="loading loading-spinner loading-xs text-secondary"></span>
          <span class="text-base-content/70">Asking the AI which skills this goal needs...</span>
        <% :agent -> %>
          <span class="badge badge-secondary badge-soft gap-1">
            <.icon name="hero-sparkles" class="size-3" /> AI suggestion
          </span>
          <span class="text-base-content/70">Checked against the skill graph.</span>
          <.ask_button id={@ask_id} event="ask_agent" label="Ask again" />
        <% :graph -> %>
          <span class="badge badge-ghost gap-1">
            <.icon name="hero-share" class="size-3" /> Graph-based result
          </span>
          <.ask_button id={@ask_id} event="ask_agent" label="Suggest with AI" />
        <% {:fallback, reason} -> %>
          <span class="badge badge-warning badge-soft gap-1">
            <.icon name="hero-exclamation-triangle" class="size-3" />
            AI unavailable — graph-based result
          </span>
          <span id={"#{@id}-reason"} class="text-base-content/60">
            {LLM.describe_error(reason)}.
          </span>
          <.ask_button id={@ask_id} event="ask_agent" label="Retry with AI" />
      <% end %>
    </div>
    """
  end

  attr :hidden, :boolean, default: false
  attr :goal, :any, required: true, doc: "the goal, or nil"
  attr :goal_form, :any, required: true, doc: "the goal form while editing, or nil"
  attr :gap, :any, required: true, doc: "the stream of gap items"
  attr :gap_count, :integer, required: true
  attr :covered, :list, required: true
  attr :no_targets, :boolean, required: true, doc: "the goal requires no skill yet"
  attr :excluded_ids, :list, required: true
  attr :skill_options, :list, required: true, doc: "skills that can still be added"
  attr :agent_skills, :any, required: true, doc: "see `agent_status/1`"
  attr :goal_skill_form, :any, required: true

  @doc "The Goal tab: the goal, and the gap between the profile and it."
  def goal_tab(assigns) do
    ~H"""
    <div id="tab-goal" class={["space-y-8", @hidden && "hidden"]}>
      <section id="goal" class="space-y-4">
        <div class="flex items-center justify-between">
          <h2 class="text-sm font-medium uppercase tracking-wide text-base-content/60">
            Your goal
          </h2>
          <.button :if={@goal && !@goal_form} id="edit-goal" phx-click="edit_goal">
            <.icon name="hero-pencil-square" class="size-4" /> Change goal
          </.button>
        </div>

        <div
          :if={!@goal && !@goal_form}
          class="rounded-xl border border-dashed border-base-300 p-6 text-center space-y-3"
        >
          <p class="text-base-content/70">
            No goal yet. A role, a project or a new stack you want to learn.
          </p>
          <.button id="set-goal" variant="primary" phx-click="edit_goal">Set a goal</.button>
        </div>

        <div :if={@goal && !@goal_form} class="rounded-xl border border-base-300 bg-base-100 p-5">
          <.goal_summary goal={@goal} />
        </div>

        <.form
          :if={@goal_form}
          for={@goal_form}
          id="goal-form"
          phx-change="change_goal"
          phx-submit="save_goal"
          class="grid gap-x-4 rounded-xl border border-base-300 bg-base-100 p-5 sm:grid-cols-[12rem_1fr]"
        >
          <.input field={@goal_form[:kind]} type="select" label="Kind" options={kind_options()} />
          <.input
            field={@goal_form[:title]}
            label="Goal"
            placeholder={title_placeholder(kind(@goal_form))}
            list="goal-titles"
            phx-debounce="400"
            required
          />
          <datalist id="goal-titles">
            <option :for={title <- Goals.title_suggestions(kind(@goal_form))} value={title} />
          </datalist>
          <div id="goal-ideas" class="flex flex-wrap items-center gap-2 sm:col-start-2 -mt-1 mb-3">
            <span class="text-xs text-base-content/60">Ideas:</span>
            <button
              :for={title <- Goals.title_ideas(kind(@goal_form))}
              type="button"
              phx-click="pick_goal_title"
              phx-value-title={title}
              class="rounded-full border border-base-300 px-3 py-1 text-xs text-base-content/80 transition hover:border-primary hover:text-primary"
            >
              {title}
            </button>
          </div>
          <div class="sm:col-span-2">
            <.input
              field={@goal_form[:description]}
              type="textarea"
              phx-debounce="blur"
              label="Describe it in your own words (optional)"
              placeholder="What you want to build or where you want to work, and anything you already know you need."
            />
          </div>
          <div class="flex gap-2 sm:col-span-2">
            <.button variant="primary" phx-disable-with="Finding skills...">Save goal</.button>
            <.button type="button" phx-click="cancel_goal">Cancel</.button>
          </div>
        </.form>
      </section>

      <section :if={@goal} id="gap" class="space-y-4">
        <div class="flex flex-wrap items-baseline justify-between gap-2">
          <h2 class="text-sm font-medium uppercase tracking-wide text-base-content/60">
            Gap analysis
          </h2>
          <p id="gap-summary" class="text-sm text-base-content/70">
            {quantity(@gap_count, "skill")} to learn · {length(@covered)} already covered
          </p>
        </div>

        <.agent_status status={@agent_skills} />

        <div class="grid gap-6 md:grid-cols-[1fr_18rem]">
          <ul
            id="gap-items"
            phx-update="stream"
            class="divide-y divide-base-300 rounded-xl border border-base-300 bg-base-100"
          >
            <li id="gap-empty" class="hidden only:block p-6 text-center text-base-content/60">
              <%= if @no_targets do %>
                No skills found for this goal yet. Ask the agent above, or add the skills
                you need here.
              <% else %>
                Nothing missing. Your profile already covers this goal.
              <% end %>
            </li>
            <.gap_row :for={{id, item} <- @gap} id={id} item={item} />
          </ul>

          <div class="space-y-6">
            <div class="rounded-xl border border-base-300 bg-base-100 p-5">
              <h3 class="mb-3 font-medium">Add a skill to the goal</h3>
              <.form for={@goal_skill_form} id="add-goal-skill-form" phx-submit="add_goal_skill">
                <.input
                  field={@goal_skill_form[:skill_id]}
                  type="select"
                  label="Skill"
                  prompt="Choose a skill"
                  options={@skill_options}
                  required
                />
                <.input
                  field={@goal_skill_form[:target_level]}
                  type="select"
                  label="Level needed"
                  options={level_options()}
                />
                <.button class="btn btn-primary w-full">Add to goal</.button>
              </.form>
            </div>

            <div :if={@covered != []} id="covered" class="space-y-2">
              <h3 class="text-sm font-medium">Already covered</h3>
              <div class="flex flex-wrap gap-2">
                <span :for={item <- @covered} class="badge badge-success badge-soft gap-1">
                  <.icon name="hero-check" class="size-3" /> {skill_name(item.skill_id)}
                </span>
              </div>
            </div>

            <div :if={@excluded_ids != []} id="excluded" class="space-y-2">
              <h3 class="text-sm font-medium">Removed by you</h3>
              <div class="flex flex-wrap gap-2">
                <button
                  :for={id <- @excluded_ids}
                  type="button"
                  id={"restore-#{id}"}
                  phx-click="restore_skill"
                  phx-value-skill_id={id}
                  class="badge badge-ghost gap-1 hover:badge-primary"
                  title="Put it back in the gap"
                >
                  <.icon name="hero-arrow-uturn-left" class="size-3" /> {skill_name(id)}
                </button>
              </div>
            </div>
          </div>
        </div>
      </section>
    </div>
    """
  end

  defp source_label(:catalog), do: "Role"
  defp source_label(:text), do: "Your goal"
  defp source_label(:agent), do: "AI"
  defp source_label(:manual), do: "Added by you"
  defp source_label(:prerequisite), do: "Prerequisite"

  # The goal tab keeps the plain ids its tests and links rely on.
  defp ask_id("agent-skills"), do: "ask-agent"
  defp ask_id(id), do: "#{id}-ask"
end
