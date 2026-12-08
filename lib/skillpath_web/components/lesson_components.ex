defmodule SkillpathWeb.LessonComponents do
  @moduledoc """
  The lesson "Coach me" writes for a step (`Skillpath.Coach.Guidance`).
  """

  use Phoenix.Component

  import SkillpathWeb.AgentComponents
  import SkillpathWeb.CoreComponents, only: [icon: 1]

  alias Skillpath.Coach.Guidance
  alias Skillpath.LLM

  attr :skill_id, :integer, required: true

  attr :guidance, :any,
    required: true,
    doc: "`nil`, `:loading`, or `{%Guidance{}, :agent | {:fallback, reason}}`"

  attr :saved?, :boolean, default: false, doc: "the agent's lesson is stored"

  @doc """
  The coach's lesson for a step: a skeleton while the agent writes it,
  then the lesson with a badge saying who wrote it. An agent lesson can
  be written again; a graph lesson offers to retry with the AI.
  """
  def step_guidance(%{guidance: nil} = assigns), do: ~H""

  def step_guidance(%{guidance: :loading} = assigns) do
    ~H"""
    <div
      id={"guidance-#{@skill_id}"}
      data-source="loading"
      role="status"
      aria-live="polite"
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

  def step_guidance(%{guidance: {%Guidance{} = guidance, source}} = assigns) do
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
end
