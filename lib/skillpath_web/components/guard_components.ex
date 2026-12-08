defmodule SkillpathWeb.GuardComponents do
  @moduledoc """
  The agent health dock: a live view of `Skillpath.LLM.Guard`. It shows
  the circuit breaker's state, the recent agent calls and how each one
  ended, and, when `:chaos_controls` is on, buttons that inject faults
  so the fallback can be watched taking over.
  """

  use Phoenix.Component

  import SkillpathWeb.CoreComponents, only: [icon: 1]

  alias Skillpath.LLM

  @fault_labels [
    timeout: "Timeout",
    unavailable: "HTTP 5xx",
    rate_limited: "Rate limit",
    invalid_json: "Bad JSON"
  ]

  @doc "The dock. `guard` is a `Skillpath.LLM.Guard` snapshot, or nil when the guard is down."
  attr :guard, :map, default: nil
  attr :open, :boolean, default: false
  attr :chaos, :boolean, default: false

  def guard_dock(%{guard: nil} = assigns), do: ~H""

  def guard_dock(assigns) do
    ~H"""
    <aside
      id="guard-dock"
      data-state={@guard.state}
      class="fixed right-3 bottom-3 z-40 flex max-w-[calc(100vw-1.5rem)] flex-col items-end gap-2 sm:right-5 sm:bottom-5"
    >
      <div
        :if={@open}
        id="guard-panel"
        class="w-[22rem] max-w-full space-y-4 rounded-2xl border border-base-300 bg-base-100/95 p-4 shadow-2xl backdrop-blur animate-[pop-in_0.2s_ease-out]"
      >
        <div class="flex items-start justify-between gap-2">
          <div>
            <h2 class="font-semibold">Agent health</h2>
            <p class="text-xs text-base-content/60">
              Every AI call goes through a circuit breaker. When it opens, the graph answers at once.
            </p>
          </div>
          <button
            type="button"
            phx-click="toggle_guard"
            class="btn btn-ghost btn-sm btn-square"
            aria-label="Close agent health"
          >
            <.icon name="hero-x-mark" class="size-4" />
          </button>
        </div>

        <.state_track state={@guard.state} />

        <p id="guard-state-note" class="text-sm text-base-content/80">
          {state_note(@guard)}
        </p>

        <div class="space-y-1">
          <div class="flex justify-between text-xs text-base-content/60">
            <span>Failures in a row</span>
            <span id="guard-failures">{@guard.failures}/{@guard.threshold}</span>
          </div>
          <div class="flex gap-1">
            <span
              :for={i <- 1..@guard.threshold}
              class={[
                "h-1.5 flex-1 rounded-full transition-colors duration-300",
                if(i <= @guard.failures, do: "bg-error", else: "bg-base-300")
              ]}
            ></span>
          </div>
        </div>

        <dl id="guard-stats" class="grid grid-cols-3 gap-2 text-center">
          <.stat label="AI answers" value={@guard.stats.agent} class="text-primary" />
          <.stat label="Fallbacks" value={@guard.stats.fallback} class="text-warning" />
          <.stat label="Skipped" value={@guard.stats.short_circuit} class="text-error" />
        </dl>

        <div :if={@chaos} id="guard-chaos" class="space-y-2">
          <h3 class="text-xs font-medium uppercase tracking-wide text-base-content/60">
            Inject a fault
          </h3>
          <div class="flex flex-wrap gap-1.5">
            <button
              type="button"
              id="fault-none"
              phx-click="set_fault"
              phx-value-fault="none"
              aria-pressed={to_string(is_nil(@guard.fault))}
              class={["btn btn-xs", if(is_nil(@guard.fault), do: "btn-success", else: "btn-ghost")]}
            >
              None
            </button>
            <button
              :for={{fault, label} <- fault_labels()}
              type="button"
              id={"fault-#{fault}"}
              phx-click="set_fault"
              phx-value-fault={fault}
              aria-pressed={to_string(@guard.fault == fault)}
              class={["btn btn-xs", if(@guard.fault == fault, do: "btn-error", else: "btn-ghost")]}
            >
              {label}
            </button>
          </div>
          <button
            type="button"
            id="guard-reset"
            phx-click="reset_guard"
            class="btn btn-ghost btn-xs gap-1"
          >
            <.icon name="hero-arrow-path" class="size-3" /> Close the breaker and clear the log
          </button>
        </div>

        <div class="space-y-2">
          <h3 class="text-xs font-medium uppercase tracking-wide text-base-content/60">
            Recent calls
          </h3>
          <p :if={@guard.events == []} class="text-xs text-base-content/50">
            No AI calls yet. Try "Coach me" or "Prove it" on a step.
          </p>
          <ol id="guard-events" class="max-h-48 space-y-1 overflow-y-auto">
            <li
              :for={event <- @guard.events}
              id={"guard-event-#{event.id}"}
              data-result={result_kind(event.result)}
              class="flex items-center justify-between gap-2 rounded-lg bg-base-200/60 px-2 py-1.5 text-xs animate-[pop-in_0.2s_ease-out]"
            >
              <span class="flex min-w-0 items-center gap-1.5">
                <.icon
                  name={result_icon(event.result)}
                  class={["size-3.5 shrink-0", result_color(event.result)]}
                />
                <span class="truncate">{event.label}</span>
              </span>
              <span class="shrink-0 text-base-content/60" title={result_title(event.result)}>
                {result_label(event.result)} · {event.ms} ms
              </span>
            </li>
          </ol>
        </div>
      </div>

      <button
        type="button"
        id="guard-toggle"
        phx-click="toggle_guard"
        aria-expanded={to_string(@open)}
        aria-controls="guard-panel"
        class={[
          "flex min-h-11 items-center gap-2 rounded-full border bg-base-100 px-4 py-2 text-sm shadow-lg transition hover:-translate-y-0.5 hover:shadow-xl",
          pill_border(@guard.state)
        ]}
      >
        <span class="relative flex size-2.5">
          <span
            :if={@guard.state != :closed}
            class={[
              "absolute inline-flex size-full animate-ping rounded-full opacity-75",
              dot_color(@guard.state)
            ]}
          ></span>
          <span class={["relative inline-flex size-2.5 rounded-full", dot_color(@guard.state)]}></span>
        </span>
        <span class="font-medium">{pill_label(@guard.state)}</span>
        <span :if={@guard.fault} id="guard-fault-badge" class="badge badge-error badge-sm">
          {fault_label(@guard.fault)} injected
        </span>
      </button>
    </aside>
    """
  end

  attr :state, :atom, required: true

  defp state_track(assigns) do
    ~H"""
    <ol id="guard-track" class="grid grid-cols-3 gap-1 text-center text-xs">
      <li
        :for={
          {state, label, hint} <- [
            {:closed, "Closed", "calls go out"},
            {:open, "Open", "calls skipped"},
            {:half_open, "Half-open", "one probe"}
          ]
        }
        data-active={to_string(@state == state)}
        class={[
          "rounded-lg border px-1 py-2 transition-all duration-300",
          if(@state == state,
            do: [track_active(state), "scale-105 font-semibold shadow-sm"],
            else: "border-base-300 text-base-content/50"
          )
        ]}
      >
        <span class="block">{label}</span>
        <span class="block text-[0.65rem] font-normal opacity-75">{hint}</span>
      </li>
    </ol>
    """
  end

  attr :label, :string, required: true
  attr :value, :integer, required: true
  attr :class, :string, default: nil

  defp stat(assigns) do
    ~H"""
    <div class="rounded-lg bg-base-200/60 p-2">
      <dt class="text-[0.65rem] uppercase tracking-wide text-base-content/60">{@label}</dt>
      <dd class={["text-lg font-semibold tabular-nums", @class]}>{@value}</dd>
    </div>
    """
  end

  defp fault_labels, do: @fault_labels

  defp fault_label(fault), do: Keyword.get(@fault_labels, fault, to_string(fault))

  defp state_note(%{state: :closed, fault: nil}),
    do: "Healthy. Calls go to the AI; any failure falls back to the graph."

  defp state_note(%{state: :closed}),
    do: "A fault is injected: the next calls will fail and fall back to the graph."

  defp state_note(%{state: :open, retry_in_ms: ms}),
    do:
      "Open: the AI failed too often, so calls skip it and the graph answers instantly. " <>
        "A probe goes out in about #{div(ms + 999, 1000)} s."

  defp state_note(%{state: :half_open}),
    do:
      "Half-open: the next call is a probe. If it works the breaker closes; if not, it opens again."

  defp pill_label(:closed), do: "Agent healthy"
  defp pill_label(:open), do: "Circuit open"
  defp pill_label(:half_open), do: "Probing the agent"

  defp pill_border(:closed), do: "border-base-300"
  defp pill_border(:open), do: "border-error/60"
  defp pill_border(:half_open), do: "border-warning/60"

  defp dot_color(:closed), do: "bg-success"
  defp dot_color(:open), do: "bg-error"
  defp dot_color(:half_open), do: "bg-warning"

  defp track_active(:closed), do: "border-success bg-success/10 text-success"
  defp track_active(:open), do: "border-error bg-error/10 text-error"
  defp track_active(:half_open), do: "border-warning bg-warning/10 text-warning"

  defp result_kind(:agent), do: "agent"
  defp result_kind(:short_circuit), do: "skipped"
  defp result_kind({:fallback, _}), do: "fallback"

  defp result_icon(:agent), do: "hero-sparkles"
  defp result_icon(:short_circuit), do: "hero-bolt-slash"
  defp result_icon({:fallback, _}), do: "hero-shield-exclamation"

  defp result_color(:agent), do: "text-primary"
  defp result_color(:short_circuit), do: "text-error"
  defp result_color({:fallback, _}), do: "text-warning"

  defp result_label(:agent), do: "AI"
  defp result_label(:short_circuit), do: "skipped"
  defp result_label({:fallback, :not_configured}), do: "no key"
  defp result_label({:fallback, reason}) when is_atom(reason), do: fault_label(reason)
  defp result_label({:fallback, {:http_error, status}}), do: "HTTP #{status}"
  defp result_label({:fallback, _}), do: "failed"

  defp result_title(:agent), do: "Answered by the AI"
  defp result_title(:short_circuit), do: LLM.describe_error(:circuit_open)
  defp result_title({:fallback, reason}), do: LLM.describe_error(reason)
end
