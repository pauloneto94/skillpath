defmodule SkillpathWeb.GoalComponents do
  @moduledoc """
  Components for a person's goal and the gap analysis.
  """

  use Phoenix.Component

  import SkillpathWeb.CoreComponents, only: [icon: 1]
  import SkillpathWeb.SkillComponents
  import SkillpathWeb.CheckComponents, only: [step_check: 1]

  alias Phoenix.LiveView.JS
  alias Skillpath.Coach.Guidance
  alias Skillpath.LLM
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

  attr :status, :any,
    required: true,
    doc: "`:graph`, `:loading`, `:agent` or `{:fallback, reason}`"

  @doc """
  Where the goal's skills came from: the agent, or the graph when the
  agent was not asked or could not answer. Offers to ask (again).
  """
  def agent_status(assigns) do
    ~H"""
    <div
      id="agent-skills"
      data-source={source_attr(@status)}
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
          <.ask_button id="ask-agent" event="ask_agent" label="Ask again" />
        <% :graph -> %>
          <span class="badge badge-ghost gap-1">
            <.icon name="hero-share" class="size-3" /> Graph-based result
          </span>
          <.ask_button id="ask-agent" event="ask_agent" label="Suggest with AI" />
        <% {:fallback, reason} -> %>
          <span class="badge badge-warning badge-soft gap-1">
            <.icon name="hero-exclamation-triangle" class="size-3" />
            AI unavailable — graph-based result
          </span>
          <span id="agent-skills-reason" class="text-base-content/60">
            {LLM.describe_error(reason)}.
          </span>
          <.ask_button id="ask-agent" event="ask_agent" label="Retry with AI" />
      <% end %>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :event, :string, required: true
  attr :label, :string, required: true
  attr :rest, :global

  defp ask_button(assigns) do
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

  defp source_attr(:agent), do: "agent"
  defp source_attr({:fallback, _reason}), do: "fallback"
  defp source_attr(:loading), do: "loading"
  defp source_attr(_status), do: "graph"

  attr :path, :map, required: true

  @doc "Where the person stands on the path, in one line."
  def progress_card(assigns) do
    ~H"""
    <div id="progress" class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h2 class="text-lg font-semibold">Your path</h2>
        <p id="progress-summary" class="text-sm text-base-content/70">
          {@path.progress.done} of {@path.progress.total} steps done
          <span :if={@path.next}>
            · next:
            <span id="next-step" class="font-medium text-base-content">{skill_name(
              @path.next.skill_id
            )}</span>
          </span>
          <span :if={!@path.next} id="next-step" class="font-medium text-success">
            · Nothing left. Goal reached!
          </span>
        </p>
      </div>
      <div class="h-2 w-full overflow-hidden rounded-full bg-base-300 sm:w-48">
        <div
          class="h-full rounded-full bg-gradient-to-r from-primary to-secondary transition-all duration-700"
          role="progressbar"
          aria-valuemin="0"
          aria-valuemax="100"
          aria-valuenow={@path.progress.percent}
          style={"width: #{@path.progress.percent}%"}
        />
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :step, :map, required: true, doc: "a `Skillpath.Paths.PathStep`"

  attr :check, :any, default: nil, doc: "the running check, see `CheckComponents.step_check/1`"
  attr :last_check, :any, default: nil, doc: "the latest stored check of this step"

  attr :guidance, :any,
    default: nil,
    doc: "`nil`, `:loading`, or `{%Guidance{}, :agent | {:fallback, reason}}`"

  attr :saved_lesson?, :boolean, default: false, doc: "the coach's lesson is stored"

  @doc """
  An open step of the learning path. The active step is shown in full as
  the "next up" card; later steps are compact rows that open on click
  (and stay open while a check or guidance is on them).
  """
  def path_step(assigns) do
    assigns =
      assign(assigns,
        active?: assigns.step.status == :active,
        open?: assigns.step.status == :active or assigns.check != nil or assigns.guidance != nil
      )

    ~H"""
    <li
      id={@id}
      class={[
        "rounded-2xl border bg-base-100 transition",
        if(@active?,
          do: "border-primary/60 p-5 shadow-lg shadow-primary/5 ring-1 ring-primary/20 sm:p-6",
          else: "border-base-300 hover:border-base-content/20"
        )
      ]}
    >
      <%= if @active? do %>
        <div class="flex flex-wrap items-start justify-between gap-4">
          <div class="space-y-1">
            <p class="flex items-center gap-2 text-xs font-medium uppercase tracking-wide text-primary">
              <span class="relative flex size-2">
                <span class="absolute inline-flex size-full animate-ping rounded-full bg-primary opacity-75"></span>
                <span class="relative inline-flex size-2 rounded-full bg-primary"></span>
              </span>
              Next up · step {@step.position}
            </p>
            <h3 class="text-2xl font-semibold tracking-tight">{skill_name(@step.skill_id)}</h3>
            <p class="flex flex-wrap items-center gap-2 text-sm text-base-content/70">
              <.level_jump from={@step.from_level} to={@step.to_level} />
              <.effort_badge effort={@step.effort} />
            </p>
          </div>
        </div>
      <% else %>
        <button
          type="button"
          id={"toggle-step-#{@step.skill_id}"}
          phx-click={
            JS.toggle_class("hidden", to: "#step-body-#{@step.skill_id}")
            |> JS.toggle_class("rotate-90", to: "#step-chevron-#{@step.skill_id}")
          }
          class="flex w-full items-center gap-3 rounded-2xl px-4 py-3 text-left"
          aria-controls={"step-body-#{@step.skill_id}"}
        >
          <span class="grid size-8 shrink-0 place-items-center rounded-full border border-base-300 text-xs font-semibold text-base-content/70">
            {@step.position}
          </span>
          <span class="min-w-0 flex-1">
            <span class="block truncate font-medium">{skill_name(@step.skill_id)}</span>
            <span class="block text-xs text-base-content/60">
              <.level_jump from={@step.from_level} to={@step.to_level} />
            </span>
          </span>
          <.effort_badge effort={@step.effort} />
          <span
            id={"step-chevron-#{@step.skill_id}"}
            class={["flex transition-transform", @open? && "rotate-90"]}
          >
            <.icon name="hero-chevron-right" class="size-4 text-base-content/40" />
          </span>
        </button>
      <% end %>

      <div
        id={"step-body-#{@step.skill_id}"}
        class={["space-y-3", if(@active?, do: "mt-4", else: "px-4 pb-4"), !@open? && "hidden"]}
      >
        <ul class="space-y-1.5 text-sm text-base-content/70">
          <li :if={@step.transfer_from != []} class="flex gap-2">
            <.icon name="hero-arrows-right-left" class="mt-0.5 size-4 shrink-0 text-success" />
            <span>
              Builds on {Enum.map_join(@step.transfer_from, ", ", &skill_name/1)}, which you already know
            </span>
          </li>
          <li :if={@step.unlocks != []} class="flex gap-2">
            <.icon name="hero-lock-open" class="mt-0.5 size-4 shrink-0 text-primary" />
            <span>Unlocks {Enum.map_join(@step.unlocks, ", ", &skill_name/1)}</span>
          </li>
          <li :for={reason <- @step.reasons} class="flex gap-2">
            <.icon name="hero-flag" class="mt-0.5 size-4 shrink-0" />
            <span>{reason}</span>
          </li>
        </ul>
        <.step_guidance skill_id={@step.skill_id} guidance={@guidance} saved?={@saved_lesson?} />
        <.step_check skill_id={@step.skill_id} state={@check} last={@last_check} />
        <div :if={@check == nil} class="flex flex-wrap items-center gap-2">
          <button
            type="button"
            id={"prove-#{@step.skill_id}"}
            phx-click="start_check"
            phx-value-skill_id={@step.skill_id}
            class={[
              "btn gap-2",
              if(@active?,
                do: "btn-primary shadow-md shadow-primary/20",
                else: "btn-primary btn-soft btn-sm"
              )
            ]}
            title="Answer a question about it; a passing answer completes the step"
          >
            <.icon name="hero-academic-cap" class="size-5" /> Prove it
          </button>
          <button
            :if={@guidance == nil}
            type="button"
            id={"coach-#{@step.skill_id}"}
            phx-click="guide_step"
            phx-value-skill_id={@step.skill_id}
            class={["btn gap-2 btn-secondary btn-soft", !@active? && "btn-sm"]}
            title={
              if @saved_lesson?,
                do: "Open the lesson the coach wrote",
                else: "Ask the coach for a lesson on it"
            }
          >
            <%= if @saved_lesson? do %>
              <.icon name="hero-book-open" class="size-4" /> Open lesson
            <% else %>
              <.icon name="hero-sparkles" class="size-4" /> Coach me
            <% end %>
          </button>
          <button
            type="button"
            id={"complete-#{@step.skill_id}"}
            phx-click="complete_step"
            phx-value-skill_id={@step.skill_id}
            phx-disable-with="Saving..."
            data-confirm={"Mark #{skill_name(@step.skill_id)} as done without a check?"}
            class="btn btn-ghost btn-sm ml-auto text-base-content/60"
          >
            {if @active?, do: "Skip the check", else: "I already know this"}
          </button>
        </div>
      </div>
    </li>
    """
  end

  attr :from, :integer, required: true
  attr :to, :integer, required: true

  defp level_jump(assigns) do
    ~H"""
    <span class="inline-flex items-center gap-1">
      {level_label(@from)}
      <.icon name="hero-arrow-long-right" class="size-3.5" />
      <span class="font-medium text-base-content/80">{level_label(@to)}</span>
    </span>
    """
  end

  attr :skill_id, :integer, required: true
  attr :guidance, :any, required: true
  attr :saved?, :boolean, default: false

  defp step_guidance(%{guidance: nil} = assigns), do: ~H""

  defp step_guidance(%{guidance: :loading} = assigns) do
    ~H"""
    <div
      id={"guidance-#{@skill_id}"}
      data-source="loading"
      class="space-y-3 rounded-xl border border-secondary/30 bg-secondary/5 p-4"
    >
      <p class="flex items-center gap-2 text-sm text-base-content/80">
        <span class="loading loading-dots loading-sm text-secondary"></span>
        The coach is writing a lesson for you. It takes up to a minute.
      </p>
      <div class="space-y-2">
        <div class="h-3 w-3/4 animate-pulse rounded bg-base-300"></div>
        <div class="h-3 w-full animate-pulse rounded bg-base-300"></div>
        <div class="h-3 w-5/6 animate-pulse rounded bg-base-300"></div>
      </div>
    </div>
    """
  end

  defp step_guidance(%{guidance: {%Guidance{} = guidance, source}} = assigns) do
    assigns = assign(assigns, lesson: guidance, source: source)

    ~H"""
    <article
      id={"guidance-#{@skill_id}"}
      data-source={source_attr(@source)}
      class={[
        "space-y-5 rounded-xl border p-4 text-sm leading-relaxed sm:p-5",
        if(@source == :agent,
          do: "border-secondary/30 bg-secondary/5",
          else: "border-warning/30 bg-warning/5"
        )
      ]}
    >
      <header class="flex flex-wrap items-center gap-2">
        <%= if @source == :agent do %>
          <span class="badge badge-secondary badge-soft gap-1">
            <.icon name="hero-sparkles" class="size-3" /> AI guidance · lesson
          </span>
          <span
            :if={@saved?}
            id={"lesson-saved-#{@skill_id}"}
            class="flex items-center gap-1 text-xs text-base-content/60"
          >
            <.icon name="hero-bookmark" class="size-3.5" /> Saved
          </span>
          <button
            type="button"
            id={"new-lesson-#{@skill_id}"}
            phx-click="new_lesson"
            phx-value-skill_id={@skill_id}
            class="btn btn-ghost btn-xs gap-1 text-secondary"
            title="Ask the coach to write a new lesson"
          >
            <.icon name="hero-arrow-path" class="size-3.5" /> New lesson
          </button>
        <% else %>
          <span class="badge badge-warning badge-soft gap-1">
            <.icon name="hero-exclamation-triangle" class="size-3" />
            AI unavailable — graph-based guidance
          </span>
          <span class="text-xs text-base-content/60">
            {LLM.describe_error(elem(@source, 1))}.
          </span>
          <.ask_button
            id={"coach-#{@skill_id}"}
            event="guide_step"
            label="Retry with AI"
            phx-value-skill_id={@skill_id}
          />
        <% end %>
        <button
          type="button"
          id={"close-guidance-#{@skill_id}"}
          phx-click="close_guidance"
          phx-value-skill_id={@skill_id}
          class="btn btn-ghost btn-xs ml-auto"
          aria-label="Close the lesson"
        >
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </header>

      <p class="text-base text-base-content/90">{@lesson.summary}</p>

      <div :if={@lesson.bridge != ""} class="flex gap-3 rounded-lg bg-success/10 p-3">
        <.icon name="hero-arrows-right-left" class="mt-0.5 size-4 shrink-0 text-success" />
        <p><span class="font-medium">From what you know:</span> {@lesson.bridge}</p>
      </div>

      <section :if={@lesson.concepts != []} class="space-y-3">
        <h4 class="lesson-heading"><.icon name="hero-light-bulb" class="size-4" /> Key ideas</h4>
        <ol class="space-y-3">
          <li
            :for={{concept, index} <- Enum.with_index(@lesson.concepts, 1)}
            class="space-y-2 rounded-lg border border-base-300 bg-base-100 p-3"
          >
            <p class="font-medium">
              <span class="mr-1 text-secondary">{index}.</span> {concept.name}
            </p>
            <p class="text-base-content/80">{concept.explanation}</p>
            <pre
              :if={concept.code? and concept.example != ""}
              class="overflow-x-auto rounded-lg bg-neutral p-3 text-xs leading-relaxed text-neutral-content"
            ><code>{concept.example}</code></pre>
            <p
              :if={not concept.code? and concept.example != ""}
              class="border-l-2 border-secondary/50 pl-3 text-base-content/70 italic"
            >
              Example: {concept.example}
            </p>
          </li>
        </ol>
      </section>

      <section :if={@lesson.walkthrough != []} class="space-y-2">
        <h4 class="lesson-heading"><.icon name="hero-play" class="size-4" /> Walkthrough</h4>
        <ol class="list-decimal space-y-1.5 pl-5 text-base-content/80 marker:text-secondary">
          <li :for={item <- @lesson.walkthrough}>{item}</li>
        </ol>
      </section>

      <section :if={@lesson.pitfalls != []} class="space-y-2">
        <h4 class="lesson-heading">
          <.icon name="hero-exclamation-triangle" class="size-4" /> Common mistakes
        </h4>
        <ul class="space-y-1.5">
          <li :for={item <- @lesson.pitfalls} class="flex gap-2 text-base-content/80">
            <.icon name="hero-x-circle" class="mt-0.5 size-4 shrink-0 text-error/70" />
            <span>{item}</span>
          </li>
        </ul>
      </section>

      <section class="space-y-1 rounded-lg border border-primary/30 bg-primary/5 p-3">
        <h4 class="lesson-heading text-primary">
          <.icon name="hero-pencil-square" class="size-4" /> Practice
        </h4>
        <p>{@lesson.exercise}</p>
      </section>

      <section :if={@lesson.actions != []} class="space-y-2">
        <h4 class="lesson-heading"><.icon name="hero-forward" class="size-4" /> Then</h4>
        <ul class="list-disc space-y-1 pl-5 text-base-content/80">
          <li :for={action <- @lesson.actions}>{action}</li>
        </ul>
      </section>

      <section :if={@lesson.resources != []} class="space-y-2">
        <h4 class="lesson-heading"><.icon name="hero-book-open" class="size-4" /> Read</h4>
        <ul class="space-y-1 text-base-content/80">
          <li :for={item <- @lesson.resources} class="flex gap-2">
            <.icon name="hero-document-text" class="mt-0.5 size-4 shrink-0 text-base-content/50" />
            <span>{item}</span>
          </li>
        </ul>
      </section>

      <p class="flex gap-2 border-t border-base-300 pt-3 text-base-content/80">
        <.icon name="hero-check-badge" class="mt-0.5 size-4 shrink-0 text-success" />
        <span><span class="font-medium">Done when:</span> {@lesson.done_when}</span>
      </p>
      <p class="text-xs text-base-content/60">
        Ready? Use <span class="font-medium">Prove it</span> to check what you learned.
      </p>
    </article>
    """
  end

  attr :step, :map, required: true
  attr :check, :any, default: nil, doc: "the latest stored check of this step"

  @doc "A finished step, shown above the open ones."
  def done_step(assigns) do
    ~H"""
    <li id={"done-#{@step.skill_id}"} class="flex items-center gap-4">
      <span class="grid size-9 shrink-0 place-items-center rounded-full bg-success text-success-content">
        <.icon name="hero-check" class="size-5" />
      </span>
      <div class="flex flex-1 items-center justify-between rounded-xl border border-base-300 bg-base-100/60 px-4 py-2">
        <p class="font-medium text-base-content/70 line-through decoration-base-content/30">
          {skill_name(@step.skill_id)}
        </p>
        <div class="flex items-center gap-2">
          <span
            :if={@check && @check.outcome == :passed}
            id={"proven-#{@step.skill_id}"}
            class={[
              "badge badge-sm gap-1",
              if(@check.graded_by == :agent,
                do: "badge-success badge-soft",
                else: "badge-warning badge-soft"
              )
            ]}
            title={if @check.graded_by == :agent, do: "Graded by the AI", else: "Graded by the graph"}
          >
            <.icon name="hero-academic-cap" class="size-3" /> Proven {@check.score}
          </span>
          <p class="text-xs text-base-content/60">Reached {level_label(@step.to_level)}</p>
        </div>
      </div>
    </li>
    """
  end

  attr :revisions, :list, required: true
  attr :retired, :list, required: true

  @doc "How the path changed over time, newest first."
  def revision_log(assigns) do
    ~H"""
    <aside id="revisions" class="h-fit space-y-3 rounded-xl border border-base-300 bg-base-100 p-5">
      <h3 class="font-medium">Path history</h3>
      <ol class="space-y-3">
        <li
          :for={{revision, index} <- Enum.with_index(@revisions)}
          id={"revision-#{revision.number}"}
          class={["space-y-1 text-sm", index > 0 && "opacity-70"]}
        >
          <p class="font-medium">
            #{revision.number} · {cause_label(revision.cause)}
          </p>
          <.revision_line icon="hero-plus" label="Added" ids={revision.added} />
          <.revision_line icon="hero-minus" label="Removed" ids={revision.removed} />
          <.revision_line icon="hero-check" label="Done" ids={revision.completed} />
          <.revision_line icon="hero-archive-box" label="No longer needed" ids={revision.retired} />
          <.revision_line icon="hero-lock-closed" label="Kept as done" ids={revision.kept_done} />
          <p :if={revision.reordered} class="text-base-content/60">
            <.icon name="hero-arrows-up-down" class="size-3" /> Remaining steps reordered
          </p>
        </li>
      </ol>
      <div :if={@retired != []} id="retired" class="space-y-1 border-t border-base-300 pt-3 text-sm">
        <p class="font-medium">Done earlier, not needed now</p>
        <p class="text-base-content/60">{Enum.map_join(@retired, ", ", &skill_name(&1.skill_id))}</p>
      </div>
    </aside>
    """
  end

  attr :icon, :string, required: true
  attr :label, :string, required: true
  attr :ids, :list, required: true

  defp revision_line(assigns) do
    ~H"""
    <p :if={@ids != []} class="text-base-content/70">
      <.icon name={@icon} class="size-3" /> {@label}: {Enum.map_join(@ids, ", ", &skill_name/1)}
    </p>
    """
  end

  defp cause_label(:created), do: "Path created"
  defp cause_label(:goal_changed), do: "Goal changed"
  defp cause_label(:gap_edited), do: "Gap edited"
  defp cause_label(:profile_changed), do: "Profile changed"
  defp cause_label(:step_completed), do: "Step completed"
  defp cause_label(:agent_suggested), do: "AI suggestions applied"
  defp cause_label(:step_proven), do: "Step proven in a check"
  defp cause_label(:partial_credit), do: "Partial credit from a check"

  attr :effort, :atom, required: true

  defp effort_badge(assigns) do
    ~H"""
    <span class="badge badge-sm badge-ghost" title="Rough effort from the level jump">
      {effort_label(@effort)}
    </span>
    """
  end

  defp effort_label(:small), do: "Small step"
  defp effort_label(:medium), do: "Medium step"
  defp effort_label(:large), do: "Large step"

  defp source_label(:catalog), do: "Role"
  defp source_label(:text), do: "Your goal"
  defp source_label(:agent), do: "AI"
  defp source_label(:manual), do: "Added by you"
  defp source_label(:prerequisite), do: "Prerequisite"

  defp level_label(0), do: "New"
  defp level_label(level), do: UserSkill.level_name(level)
end
