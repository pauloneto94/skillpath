defmodule SkillpathWeb.MapComponents do
  @moduledoc """
  The learning path as a metro map (`Skillpath.Paths.MapLayout`): done
  stations filled, the next one pulsing, the goal as the last stop. Each
  station links to its step below. The map repeats the list of steps,
  so it is hidden from screen readers and its links stay out of the tab
  order; the figure's caption sums it up.
  """

  use Phoenix.Component

  import SkillpathWeb.SkillComponents, only: [skill_name: 1]

  alias Skillpath.Paths.MapLayout

  @doc "The map of a path: done steps first, then open steps, then the goal."
  attr :path, :map, required: true
  attr :goal, :map, required: true

  def path_map(assigns) do
    steps = assigns.path.done ++ assigns.path.open

    assigns =
      assign(assigns, wide: MapLayout.layout(steps, 7), narrow: MapLayout.layout(steps, 2))

    ~H"""
    <figure
      id="path-map"
      class="order-last overflow-hidden rounded-xl border border-base-300 bg-base-100 p-3 sm:order-none sm:p-5"
    >
      <figcaption class="sr-only">
        Map of the learning path: {length(@path.done)} done, {length(@path.open)} to go.
      </figcaption>
      <.map_svg id="path-map-wide" layout={@wide} goal={@goal} class="hidden sm:block" />
      <.map_svg id="path-map-narrow" layout={@narrow} goal={@goal} class="sm:hidden" />
      <div class="mt-2 flex flex-wrap justify-center gap-4 text-xs text-base-content/60">
        <span class="flex items-center gap-1.5">
          <span class="size-2.5 rounded-full bg-success"></span> Done
        </span>
        <span class="flex items-center gap-1.5">
          <span class="size-2.5 rounded-full bg-primary"></span> Next up
        </span>
        <span class="flex items-center gap-1.5">
          <span class="size-2.5 rounded-full border-2 border-base-content/30"></span> Later
        </span>
      </div>
    </figure>
    """
  end

  attr :id, :string, required: true
  attr :layout, :map, required: true
  attr :goal, :map, required: true
  attr :class, :string, default: nil

  defp map_svg(assigns) do
    ~H"""
    <svg
      id={@id}
      viewBox={"0 0 #{@layout.width} #{@layout.height}"}
      class={["mx-auto h-auto w-full", @class]}
      style={"max-width: #{@layout.width}px"}
      role="img"
      aria-hidden="true"
    >
      <path
        :for={track <- @layout.tracks}
        d={track.d}
        fill="none"
        stroke-width="8"
        stroke-linecap="round"
        class={track_class(track.status)}
      />
      <.station :for={station <- @layout.stations} station={station} goal={@goal} prefix={@id} />
    </svg>
    """
  end

  attr :station, :map, required: true
  attr :goal, :map, required: true
  attr :prefix, :string, required: true, doc: "two maps share the page, so ids carry the map's id"

  defp station(%{station: %{status: :goal}} = assigns) do
    ~H"""
    <g data-station="goal" class="text-base-content">
      <title>Goal: {@goal.title}</title>
      <circle
        cx={@station.x}
        cy={@station.y}
        r="20"
        class="fill-base-100 stroke-base-content"
        stroke-width="4"
      />
      <path
        d={"M #{@station.x - 6} #{@station.y + 9} V #{@station.y - 10} L #{@station.x + 9} #{@station.y - 5} L #{@station.x - 6} #{@station.y}"}
        class="fill-base-content stroke-base-content"
        stroke-width="2"
        stroke-linejoin="round"
      />
      <text
        x={@station.x}
        y={@station.y + 40}
        text-anchor="middle"
        class="fill-current text-[13px] font-semibold"
      >
        {short(@goal.title, 18)}
      </text>
    </g>
    """
  end

  defp station(assigns) do
    assigns =
      assign(assigns,
        name: skill_name(assigns.station.step.skill_id),
        href: "##{anchor(assigns.station)}",
        number: assigns.station.index + 1
      )

    ~H"""
    <a
      href={@href}
      id={"#{@prefix}-#{@station.step.skill_id}"}
      data-station={@station.status}
      tabindex="-1"
      class="group cursor-pointer"
    >
      <title>{@name} · {status_label(@station.status)}</title>
      <circle
        :if={@station.status == :active}
        cx={@station.x}
        cy={@station.y}
        r="18"
        class="station-pulse fill-primary/40"
      />
      <circle
        cx={@station.x}
        cy={@station.y}
        r="18"
        stroke-width="4"
        class={["transition-all duration-300 group-hover:stroke-[6]", station_class(@station.status)]}
      />
      <path
        :if={@station.status == :done}
        d={"M #{@station.x - 7} #{@station.y} l 5 5 l 9 -10"}
        fill="none"
        stroke-width="3"
        stroke-linecap="round"
        stroke-linejoin="round"
        class="stroke-success-content"
      />
      <text
        :if={@station.status != :done}
        x={@station.x}
        y={@station.y + 5}
        text-anchor="middle"
        class={["text-[13px] font-semibold", number_class(@station.status)]}
      >
        {@number}
      </text>
      <text
        x={@station.x}
        y={@station.y + 40}
        text-anchor="middle"
        class={[
          "text-[13px] transition-colors group-hover:fill-primary",
          label_class(@station.status)
        ]}
      >
        {short(@name, 18)}
      </text>
    </a>
    """
  end

  defp anchor(%{status: :done, step: step}), do: "done-#{step.skill_id}"
  defp anchor(%{step: step}), do: "step-#{step.skill_id}"

  defp status_label(:done), do: "done"
  defp status_label(:active), do: "next up"
  defp status_label(:pending), do: "later"

  defp track_class(:done), do: "stroke-success"
  defp track_class(:active), do: "track-flow stroke-primary"
  defp track_class(_status), do: "stroke-base-300"

  defp station_class(:done), do: "fill-success stroke-success"
  defp station_class(:active), do: "fill-primary stroke-primary"
  defp station_class(:pending), do: "fill-base-100 stroke-base-content/30"

  defp number_class(:active), do: "fill-primary-content"
  defp number_class(:pending), do: "fill-base-content/60"

  defp label_class(:done), do: "fill-base-content/50"
  defp label_class(:active), do: "fill-base-content font-semibold"
  defp label_class(:pending), do: "fill-base-content/70"

  defp short(text, max) do
    if String.length(text) > max, do: String.slice(text, 0, max - 1) <> "…", else: text
  end
end
