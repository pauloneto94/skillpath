defmodule SkillpathWeb.CheckComponents do
  @moduledoc """
  The "Prove it" check on a path step: the agent asks a question, the
  person answers, the agent grades. Every grade says who graded it.
  """

  use Phoenix.Component

  import SkillpathWeb.CoreComponents, only: [icon: 1, input: 1]
  import SkillpathWeb.SkillComponents

  alias Skillpath.Coach
  alias Skillpath.Coach.Verdict
  alias Skillpath.LLM
  alias Skillpath.Profiles.UserSkill

  @doc """
  The check area of an open step. `state` is `nil` (no check running),
  `:loading`, `{:asking, challenge, source, form}`,
  `{:grading, challenge, source, answer}` or `{:result, challenge, verdict, source}`.
  """
  attr :skill_id, :integer, required: true
  attr :state, :any, required: true
  attr :last, :any, default: nil, doc: "the latest stored `Skillpath.Paths.Check`, if any"

  def step_check(%{state: nil} = assigns) do
    ~H"""
    <p
      :if={@last && @last.outcome != :passed}
      id={"last-check-#{@skill_id}"}
      class="text-xs text-base-content/60"
    >
      Last check: {@last.score}/100 · {outcome_label(@last.outcome)} · graded by {grader_label(
        @last.graded_by
      )}
    </p>
    """
  end

  def step_check(%{state: :loading} = assigns) do
    ~H"""
    <div
      id={"check-#{@skill_id}"}
      data-state="loading"
      class="flex items-center gap-2 rounded-lg bg-base-200 p-3 text-sm text-base-content/70"
    >
      <span class="loading loading-dots loading-sm"></span> Writing a question for you...
    </div>
    """
  end

  def step_check(%{state: {:asking, challenge, source, form}} = assigns) do
    assigns = assign(assigns, challenge: challenge, source: source, form: form)

    ~H"""
    <div
      id={"check-#{@skill_id}"}
      data-state="asking"
      class="space-y-3 rounded-lg border border-primary/30 bg-primary/5 p-4"
    >
      <div class="flex flex-wrap items-center justify-between gap-2">
        <p class="text-xs font-semibold uppercase tracking-wide text-primary">
          Prove it · {UserSkill.level_name(@challenge.level)}
        </p>
        <.check_source source={@source} what="question" />
      </div>
      <p id={"check-question-#{@skill_id}"} class="font-medium leading-relaxed">
        {@challenge.question}
      </p>
      <p :if={@challenge.hint} class="text-sm text-base-content/60">
        <.icon name="hero-light-bulb" class="size-4 align-text-bottom" /> {@challenge.hint}
      </p>
      <.form for={@form} id={"check-form-#{@skill_id}"} phx-submit="submit_check">
        <input type="hidden" name="skill_id" value={@skill_id} />
        <.input
          field={@form[:answer]}
          type="textarea"
          label="Your answer"
          placeholder="Three to six sentences, in your own words."
          required
          minlength={Coach.min_answer_length()}
          rows="4"
        />
        <div class="flex flex-wrap justify-end gap-2">
          <button
            type="button"
            phx-click="cancel_check"
            phx-value-skill_id={@skill_id}
            class="btn btn-ghost btn-sm"
          >
            Not now
          </button>
          <button type="submit" class="btn btn-primary btn-sm" phx-disable-with="Sending...">
            <.icon name="hero-paper-airplane" class="size-4" /> Grade my answer
          </button>
        </div>
      </.form>
    </div>
    """
  end

  def step_check(%{state: {:grading, challenge, _source, _answer}} = assigns) do
    assigns = assign(assigns, :challenge, challenge)

    ~H"""
    <div
      id={"check-#{@skill_id}"}
      data-state="grading"
      class="space-y-2 rounded-lg border border-primary/30 bg-primary/5 p-4 text-sm"
    >
      <p class="font-medium">{@challenge.question}</p>
      <p class="flex items-center gap-2 text-base-content/70">
        <span class="loading loading-spinner loading-sm"></span> Grading your answer...
      </p>
    </div>
    """
  end

  def step_check(%{state: {:result, challenge, verdict, source}} = assigns) do
    assigns = assign(assigns, challenge: challenge, verdict: verdict, source: source)

    ~H"""
    <div
      id={"check-#{@skill_id}"}
      data-state="result"
      data-outcome={@verdict.outcome}
      class={[
        "space-y-3 rounded-lg border p-4",
        if(@verdict.outcome == :partial,
          do: "border-warning/40 bg-warning/5",
          else: "border-error/40 bg-error/5"
        )
      ]}
    >
      <.verdict_summary verdict={@verdict} source={@source} />
      <.expected_points challenge={@challenge} />
      <div class="flex flex-wrap justify-end gap-2">
        <button
          type="button"
          phx-click="cancel_check"
          phx-value-skill_id={@skill_id}
          class="btn btn-ghost btn-sm"
        >
          Close
        </button>
        <button
          type="button"
          id={"retry-check-#{@skill_id}"}
          phx-click="start_check"
          phx-value-skill_id={@skill_id}
          class="btn btn-primary btn-soft btn-sm"
        >
          <.icon name="hero-arrow-path" class="size-4" /> New question
        </button>
      </div>
    </div>
    """
  end

  @doc "The card shown after a step is proven: the score and who graded it."
  attr :proof, :any, required: true, doc: "`{skill_id, challenge, verdict, source}` or nil"

  def proof_card(%{proof: nil} = assigns), do: ~H""

  def proof_card(%{proof: {skill_id, challenge, verdict, source}} = assigns) do
    assigns =
      assign(assigns, skill_id: skill_id, challenge: challenge, verdict: verdict, source: source)

    ~H"""
    <div
      id="proof"
      data-skill={@skill_id}
      phx-hook=".ScrollIntoView"
      class="animate-[pop-in_0.4s_ease-out] scroll-mt-24 space-y-3 rounded-xl border border-success/40 bg-success/5 p-5"
    >
      <script :type={Phoenix.LiveView.ColocatedHook} name=".ScrollIntoView">
        export default {
          mounted() {
            this.el.scrollIntoView({behavior: "smooth", block: "start"})
          }
        }
      </script>
      <div class="flex items-start justify-between gap-3">
        <p class="text-lg font-semibold">
          <.icon name="hero-trophy" class="size-5 text-success" /> {skill_name(@skill_id)} proven
        </p>
        <button
          type="button"
          phx-click="dismiss_proof"
          class="btn btn-ghost btn-sm btn-square"
          aria-label="Close"
        >
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </div>
      <.verdict_summary verdict={@verdict} source={@source} />
    </div>
    """
  end

  attr :check, :any, required: true, doc: "a stored `Skillpath.Paths.Check`"

  @doc "The latest stored check of a step: the question, the score and who graded it."
  def stored_check(assigns) do
    ~H"""
    <div id={"stored-check-#{@check.skill_id}"} class="space-y-3 pt-1">
      <p class="text-sm text-base-content/70">{@check.question}</p>
      <div class="flex items-start gap-4">
        <.score_ring score={@check.score} outcome={@check.outcome} />
        <div class="min-w-0 flex-1 space-y-2">
          <div class="flex flex-wrap items-center gap-2">
            <span class={["badge badge-sm", outcome_class(@check.outcome)]}>
              {outcome_label(@check.outcome)}
            </span>
            <span class="text-xs text-base-content/60">
              Graded by {grader_label(@check.graded_by)}
            </span>
          </div>
          <p class="text-sm leading-relaxed">{@check.feedback}</p>
        </div>
      </div>
    </div>
    """
  end

  attr :verdict, Verdict, required: true
  attr :source, :any, required: true

  defp verdict_summary(assigns) do
    ~H"""
    <div class="flex items-start gap-4">
      <.score_ring score={@verdict.score} outcome={@verdict.outcome} />
      <div class="min-w-0 flex-1 space-y-2">
        <div class="flex flex-wrap items-center gap-2">
          <span class={["badge badge-sm", outcome_class(@verdict.outcome)]}>
            {outcome_label(@verdict.outcome)}
          </span>
          <.check_source source={@source} what="grade" />
        </div>
        <p class="text-sm leading-relaxed">{@verdict.feedback}</p>
        <ul :if={@verdict.strengths != [] or @verdict.gaps != []} class="space-y-1 text-sm">
          <li :for={item <- @verdict.strengths} class="flex gap-2 text-success">
            <.icon name="hero-check-circle" class="mt-0.5 size-4 shrink-0" />
            <span class="text-base-content/80">{item}</span>
          </li>
          <li :for={item <- @verdict.gaps} class="flex gap-2 text-warning">
            <.icon name="hero-exclamation-circle" class="mt-0.5 size-4 shrink-0" />
            <span class="text-base-content/80">{item}</span>
          </li>
        </ul>
        <p :if={@verdict.outcome == :partial} class="text-sm text-base-content/70">
          Partial credit: your level went up one step. Take another check to finish it.
        </p>
      </div>
    </div>
    """
  end

  attr :challenge, :any, required: true

  defp expected_points(assigns) do
    ~H"""
    <details class="text-sm">
      <summary class="cursor-pointer text-base-content/70">What a strong answer covers</summary>
      <ul class="mt-2 list-disc space-y-1 pl-5 text-base-content/70">
        <li :for={point <- @challenge.key_points}>{point}</li>
      </ul>
    </details>
    """
  end

  attr :score, :integer, required: true
  attr :outcome, :atom, required: true

  # A ring that fills with the score; the pass mark is where it turns green.
  defp score_ring(assigns) do
    ~H"""
    <div class="relative size-16 shrink-0" role="img" aria-label={"Score #{@score} of 100"}>
      <svg viewBox="0 0 36 36" class="size-16 -rotate-90">
        <circle cx="18" cy="18" r="15.9155" fill="none" class="stroke-base-300" stroke-width="3" />
        <circle
          cx="18"
          cy="18"
          r="15.9155"
          fill="none"
          stroke-width="3"
          stroke-linecap="round"
          pathLength="100"
          stroke-dasharray={"#{@score} 100"}
          class={["transition-all duration-700", ring_class(@outcome)]}
        />
      </svg>
      <span class="absolute inset-0 grid place-items-center text-lg font-semibold tabular-nums">
        {@score}
      </span>
    </div>
    """
  end

  attr :source, :any, required: true
  attr :what, :string, required: true

  defp check_source(%{source: :agent} = assigns) do
    ~H"""
    <span class="badge badge-sm badge-primary badge-soft gap-1" data-source="agent">
      <.icon name="hero-sparkles" class="size-3" /> AI {@what}
    </span>
    """
  end

  defp check_source(%{source: {:fallback, reason}} = assigns) do
    assigns = assign(assigns, :reason, LLM.describe_error(reason))

    ~H"""
    <span
      class="badge badge-sm badge-warning badge-soft gap-1"
      data-source="fallback"
      title={@reason}
    >
      <.icon name="hero-shield-exclamation" class="size-3" /> Graph {@what} · {@reason}
    </span>
    """
  end

  @doc "A short label for a check outcome."
  def outcome_label(:passed), do: "Passed"
  def outcome_label(:partial), do: "Partial credit"
  def outcome_label(:failed), do: "Not yet"

  defp grader_label(:agent), do: "the AI"
  defp grader_label(:graph), do: "the graph (AI unavailable)"

  defp outcome_class(:passed), do: "badge-success"
  defp outcome_class(:partial), do: "badge-warning"
  defp outcome_class(:failed), do: "badge-error"

  defp ring_class(:passed), do: "stroke-success"
  defp ring_class(:partial), do: "stroke-warning"
  defp ring_class(:failed), do: "stroke-error"
end
