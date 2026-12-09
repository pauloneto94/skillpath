defmodule SkillpathWeb.PathComponents do
  @moduledoc """
  The learning path: the Journey tab, the steps with their checks and
  lessons, progress, finished steps and the path's history.
  """

  use Phoenix.Component

  import SkillpathWeb.CheckComponents, only: [proof_card: 1, step_check: 1, stored_check: 1]
  import SkillpathWeb.CoreComponents, only: [icon: 1]
  import SkillpathWeb.GoalComponents, only: [agent_status: 1]
  import SkillpathWeb.LessonComponents, only: [step_guidance: 1]
  import SkillpathWeb.MapComponents, only: [path_map: 1]
  import SkillpathWeb.ProfileComponents, only: [tab_path: 2]
  import SkillpathWeb.SkillComponents

  alias Phoenix.LiveView.JS

  attr :hidden, :boolean, default: false
  attr :user, :map, required: true
  attr :goal, :any, required: true, doc: "the goal, or nil"
  attr :path, :map, required: true
  attr :no_targets, :boolean, required: true, doc: "the goal requires no skill yet"
  attr :agent_skills, :any, required: true, doc: "the agent status, see `agent_status/1`"
  attr :proof, :any, required: true, doc: "the step just proven, see `proof_card/1`"
  attr :steps, :any, required: true, doc: "the stream of open steps"
  attr :guidance, :map, required: true, doc: "lesson state by skill id"
  attr :checks, :map, required: true, doc: "running checks by skill id"
  attr :lessons, :map, required: true, doc: "stored lessons by skill id"
  attr :last_checks, :map, required: true, doc: "latest stored check by skill id"

  @doc "The Journey tab: the next step, the map, the rest of the path and its history."
  def journey_tab(assigns) do
    ~H"""
    <div id="tab-journey" class={["space-y-6", @hidden && "hidden"]}>
      <div
        :if={!@goal}
        id="journey-empty"
        class="space-y-4 rounded-2xl border border-dashed border-base-300 bg-base-100/50 p-10 text-center"
      >
        <span class="mx-auto grid size-14 place-items-center rounded-2xl bg-primary/10 text-primary">
          <.icon name="hero-map" class="size-7" />
        </span>
        <div class="space-y-1">
          <h2 class="text-xl font-semibold">Where do you want to go?</h2>
          <p class="text-base-content/70">
            Pick a role, a project or a stack. Skillpath works out what you are missing and lays out the path.
          </p>
        </div>
        <.link patch={tab_path(@user, "goal")} class="btn btn-primary">
          <.icon name="hero-flag" class="size-4" /> Set a goal
        </.link>
      </div>
      <.no_skills_found
        :if={@goal && @no_targets}
        user={@user}
        goal={@goal}
        agent_skills={@agent_skills}
      />
      <section :if={@goal && !@no_targets} id="path" class="flex flex-col gap-5">
        <.agent_status
          :if={@agent_skills == :loading}
          id="journey-agent-skills"
          status={@agent_skills}
        />
        <.progress_card path={@path} />
        <.path_map :if={@path.done != [] or @path.open != []} path={@path} goal={@goal} />

        <div class="grid gap-6 md:grid-cols-[1fr_18rem]">
          <div class="space-y-3">
            <ol id="path-steps" phx-update="stream" class="space-y-2">
              <li
                id="path-empty"
                class="hidden only:block rounded-xl border border-dashed border-base-300 p-6 text-center text-base-content/60"
              >
                No open steps: the goal is covered.
              </li>
              <.path_step
                :for={{id, step} <- @steps}
                id={id}
                step={step}
                guidance={@guidance[step.skill_id]}
                saved_lesson?={Map.has_key?(@lessons, step.skill_id)}
                check={@checks[step.skill_id]}
                last_check={@last_checks[step.skill_id]}
              />
            </ol>

            <div :if={@path.done != []} class="space-y-2 pt-2">
              <h3 class="text-xs font-medium uppercase tracking-wide text-base-content/60">
                Done ({length(@path.done)})
              </h3>
              <ol id="done-steps" class="space-y-2">
                <.done_step
                  :for={step <- @path.done}
                  step={step}
                  check={@last_checks[step.skill_id]}
                  proof={@proof}
                />
              </ol>
            </div>
          </div>

          <.revision_log revisions={@path.revisions} retired={@path.retired} />
        </div>
      </section>
    </div>
    """
  end

  attr :user, :map, required: true
  attr :goal, :map, required: true
  attr :agent_skills, :any, required: true

  # A goal that names no known role or skill has nothing to learn yet;
  # that is not the same as a goal the profile already covers.
  defp no_skills_found(assigns) do
    ~H"""
    <div
      id="journey-no-skills"
      class="space-y-4 rounded-2xl border border-dashed border-base-300 bg-base-100/50 p-10 text-center"
    >
      <span class="mx-auto grid size-14 place-items-center rounded-2xl bg-warning/10 text-warning">
        <.icon name="hero-magnifying-glass" class="size-7" />
      </span>
      <div class="space-y-1">
        <h2 class="text-xl font-semibold">No skills found for this goal yet</h2>
        <p class="mx-auto max-w-xl text-base-content/70">
          "{@goal.title}" does not name a role or a skill Skillpath knows. Ask the agent to map it,
          name a role or skill in the goal, or add the skills you need by hand.
        </p>
      </div>
      <div class="mx-auto max-w-xl text-left">
        <.agent_status id="journey-agent-skills" status={@agent_skills} />
      </div>
      <.link patch={tab_path(@user, "goal")} class="btn">
        <.icon name="hero-flag" class="size-4" /> Edit the goal or add skills
      </.link>
    </div>
    """
  end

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

  attr :step, :map, required: true
  attr :check, :any, default: nil, doc: "the latest stored check of this step"
  attr :proof, :any, default: nil, doc: "the step just proven, see `proof_card/1`"

  @doc """
  A finished step. A proven step opens to show its score; the step just
  proven opens by itself with the full grade.
  """
  def done_step(assigns) do
    assigns =
      assign(
        assigns,
        :just_proven?,
        match?({id, _, _, _} when id == assigns.step.skill_id, assigns.proof)
      )

    ~H"""
    <li id={"done-#{@step.skill_id}"} class="flex items-start gap-4">
      <span class="mt-1 grid size-9 shrink-0 place-items-center rounded-full bg-success text-success-content">
        <.icon name="hero-check" class="size-5" />
      </span>
      <details
        id={"done-details-#{@step.skill_id}"}
        open={@just_proven?}
        class="group flex-1 rounded-xl border border-base-300 bg-base-100/60"
      >
        <summary class={[
          "flex items-center justify-between gap-2 px-4 py-2 [&::-webkit-details-marker]:hidden",
          (@check || @just_proven?) && "cursor-pointer",
          !(@check || @just_proven?) && "pointer-events-none"
        ]}>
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
              title={
                if @check.graded_by == :agent, do: "Graded by the AI", else: "Graded by the graph"
              }
            >
              <.icon name="hero-academic-cap" class="size-3" /> Proven {@check.score}
            </span>
            <p class="text-xs text-base-content/60">Reached {level_label(@step.to_level)}</p>
            <.icon
              :if={@check || @just_proven?}
              name="hero-chevron-down"
              class="size-4 text-base-content/50 transition-transform group-open:rotate-180"
            />
          </div>
        </summary>
        <div class="px-4 pb-4">
          <%= if @just_proven? do %>
            <.proof_card proof={@proof} />
          <% else %>
            <.stored_check :if={@check} check={@check} />
          <% end %>
        </div>
      </details>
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
end
