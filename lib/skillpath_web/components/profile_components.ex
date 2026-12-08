defmodule SkillpathWeb.ProfileComponents do
  @moduledoc """
  The person: the page header, the profile form, the tabs and the
  My skills tab.
  """

  use Phoenix.Component

  use SkillpathWeb, :verified_routes

  import SkillpathWeb.CoreComponents, only: [button: 1, icon: 1, input: 1]
  import SkillpathWeb.SkillComponents

  @tabs [
    {"journey", "Journey", "hero-map"},
    {"skills", "My skills", "hero-user"},
    {"goal", "Goal", "hero-flag"}
  ]

  @doc "The tab names, in order."
  @spec tab_names() :: [String.t()]
  def tab_names, do: Enum.map(@tabs, &elem(&1, 0))

  @doc "The URL of a tab of a person's page; the Journey tab is the page itself."
  @spec tab_path(map(), String.t()) :: String.t()
  def tab_path(user, "journey"), do: ~p"/users/#{user}"
  def tab_path(user, tab), do: ~p"/users/#{user}?#{[tab: tab]}"

  @doc "Up to two initials of a name, for an avatar."
  @spec initials(String.t()) :: String.t()
  def initials(name) do
    name
    |> String.split()
    |> Enum.take(2)
    |> Enum.map_join(&String.first/1)
    |> String.upcase()
  end

  attr :user, :map, required: true
  attr :goal, :any, required: true, doc: "the goal, or nil"
  attr :path, :map, required: true

  @doc "The page header: who the person is, their goal and how far along they are."
  def profile_header(assigns) do
    ~H"""
    <div class="flex flex-wrap items-center justify-between gap-6 rounded-3xl border border-base-300 bg-gradient-to-br from-primary/10 via-base-100 to-secondary/10 p-5 sm:p-7">
      <div class="flex min-w-0 items-center gap-4">
        <span class="grid size-14 shrink-0 place-items-center rounded-2xl bg-primary text-xl font-semibold text-primary-content shadow-lg shadow-primary/20 sm:size-16">
          {initials(@user.name)}
        </span>
        <div class="min-w-0 space-y-1">
          <h1 class="truncate text-2xl font-semibold tracking-tight sm:text-3xl">{@user.name}</h1>
          <p class="text-sm text-base-content/70">
            {@user.headline || "No headline yet"} · {quantity(@user.years_experience || 0, "year")} of experience
          </p>
          <p :if={@goal} class="flex items-center gap-1.5 text-sm">
            <.icon name="hero-flag" class="size-4 text-primary" />
            <span class="text-base-content/60">Goal:</span>
            <span id="header-goal" class="font-medium">{@goal.title}</span>
          </p>
        </div>
      </div>
      <div class="flex items-center gap-4">
        <.progress_ring :if={@goal} percent={@path.progress.percent} />
        <button
          type="button"
          id="edit-profile"
          phx-click="edit_profile"
          class="btn btn-ghost btn-sm btn-square"
          title="Edit profile"
          aria-label="Edit profile"
        >
          <.icon name="hero-pencil-square" class="size-5" />
        </button>
      </div>
    </div>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true

  @doc "The form to edit the person's name, experience and headline."
  def profile_form(assigns) do
    ~H"""
    <.form
      for={@form}
      id="profile-form"
      phx-submit="save_profile"
      class="grid gap-x-4 rounded-xl border border-base-300 bg-base-100 p-5 sm:grid-cols-2"
    >
      <.input field={@form[:name]} label="Name" required />
      <.input field={@form[:years_experience]} type="number" label="Years of experience" min="0" />
      <div class="sm:col-span-2">
        <.input field={@form[:headline]} label="Headline" />
      </div>
      <div class="flex gap-2 sm:col-span-2">
        <.button variant="primary" phx-disable-with="Saving...">Save</.button>
        <.button type="button" phx-click="cancel_profile">Cancel</.button>
      </div>
    </.form>
    """
  end

  attr :percent, :integer, required: true

  defp progress_ring(assigns) do
    ~H"""
    <div
      class="relative size-16"
      role="progressbar"
      aria-label="Path done"
      aria-valuemin="0"
      aria-valuemax="100"
      aria-valuenow={@percent}
    >
      <svg viewBox="0 0 36 36" class="size-16 -rotate-90" aria-hidden="true">
        <circle cx="18" cy="18" r="15.9" fill="none" stroke-width="3" class="stroke-base-300" />
        <circle
          cx="18"
          cy="18"
          r="15.9"
          fill="none"
          stroke-width="3"
          stroke-linecap="round"
          stroke-dasharray={"#{@percent} 100"}
          class="stroke-primary transition-all duration-700"
        />
      </svg>
      <span class="absolute inset-0 grid place-items-center text-sm font-semibold tabular-nums">
        {@percent}%
      </span>
    </div>
    """
  end

  attr :user, :map, required: true
  attr :tab, :string, required: true
  attr :counts, :map, default: %{}, doc: "a badge per tab name, e.g. `%{\"skills\" => 4}`"

  @doc "The tabs of a person's page, kept in the URL."
  def tabs(assigns) do
    assigns = assign(assigns, :tabs, @tabs)

    ~H"""
    <nav
      id="tabs"
      aria-label="Sections of the page"
      class="sticky top-0 z-30 -mx-4 flex gap-1 overflow-x-auto border-b border-base-300 bg-base-200/90 px-4 backdrop-blur sm:mx-0 sm:px-0"
    >
      <.link
        :for={{key, label, icon} <- @tabs}
        id={"tab-link-#{key}"}
        patch={tab_path(@user, key)}
        aria-current={if(@tab == key, do: "page")}
        class={[
          "-mb-px flex min-h-11 items-center gap-2 whitespace-nowrap border-b-2 px-3 py-2.5 text-sm font-medium transition",
          if(@tab == key,
            do: "border-primary text-primary",
            else: "border-transparent text-base-content/60 hover:text-base-content"
          )
        ]}
      >
        <.icon name={icon} class="size-4" /> {label}
        <span :if={@counts[key]} class="badge badge-sm badge-ghost tabular-nums">
          {@counts[key]}
        </span>
      </.link>
    </nav>
    """
  end

  attr :hidden, :boolean, default: false
  attr :skills, :any, required: true, doc: "the stream of the person's skills"
  attr :form, Phoenix.HTML.Form, required: true, doc: "the form to add a skill"
  attr :skill_options, :list, required: true, doc: "skills the person does not have yet"

  @doc "The My skills tab: what the person knows, and a form to add more."
  def skills_tab(assigns) do
    ~H"""
    <div id="tab-skills" class={["space-y-4", @hidden && "hidden"]}>
      <p class="text-sm text-base-content/70">
        What you already know, and how well. Changing a level re-plans the path.
      </p>
      <div class="grid gap-6 md:grid-cols-[1fr_18rem]">
        <div class="space-y-3">
          <h2 class="text-sm font-medium uppercase tracking-wide text-base-content/60">
            Skills you have
          </h2>
          <ul
            id="skills"
            phx-update="stream"
            class="divide-y divide-base-300 rounded-xl border border-base-300 bg-base-100"
          >
            <li id="skills-empty" class="hidden only:block p-6 text-center text-base-content/60">
              No skills yet. Add what you already know.
            </li>
            <.skill_row :for={{id, skill} <- @skills} id={id} skill={skill} />
          </ul>
        </div>

        <div class="h-fit rounded-xl border border-base-300 bg-base-100 p-5">
          <h2 class="mb-3 font-medium">Add a skill</h2>
          <.form for={@form} id="add-skill-form" phx-change="validate_skill" phx-submit="add_skill">
            <.input
              field={@form[:skill_id]}
              type="select"
              label="Skill"
              prompt="Choose a skill"
              options={@skill_options}
              required
            />
            <.input field={@form[:level]} type="select" label="Level" options={level_options()} />
            <.input field={@form[:years]} type="number" label="Years using it" min="0" />
            <.button class="btn btn-primary w-full" phx-disable-with="Adding...">
              Add skill
            </.button>
          </.form>
        </div>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :skill, :map, required: true, doc: "a `Skillpath.Profiles.UserSkill`"

  defp skill_row(assigns) do
    ~H"""
    <li id={@id} class="flex flex-wrap items-center justify-between gap-3 p-4">
      <div class="min-w-0">
        <p class="font-medium">{skill_name(@skill.skill_id)}</p>
        <p class="text-xs text-base-content/60">
          <span :if={lineage(@skill.skill_id)}>{lineage(@skill.skill_id)} · </span>
          {quantity(@skill.years, "year")}
        </p>
      </div>
      <div class="flex items-center gap-3">
        <.level_meter level={@skill.level} />
        <form id={"level-form-#{@skill.skill_id}"} phx-change="set_level">
          <input type="hidden" name="skill_id" value={@skill.skill_id} />
          <.input
            id={"level-#{@skill.skill_id}"}
            name="level"
            type="select"
            value={@skill.level}
            options={level_options()}
            class="select select-sm w-36"
            aria-label={"Level of #{skill_name(@skill.skill_id)}"}
          />
        </form>
        <button
          type="button"
          id={"remove-skill-#{@skill.skill_id}"}
          phx-click="remove_skill"
          phx-value-skill_id={@skill.skill_id}
          class="btn btn-ghost btn-sm btn-square"
          aria-label={"Remove #{skill_name(@skill.skill_id)}"}
        >
          <.icon name="hero-trash" class="size-4" />
        </button>
      </div>
    </li>
    """
  end
end
