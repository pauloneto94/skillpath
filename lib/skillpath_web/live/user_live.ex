defmodule SkillpathWeb.UserLive do
  @moduledoc """
  One person's page: their skill profile, their goal and the gap
  between the two. Any change to the profile or the goal recalculates
  the gap.

  The agent feature runs in the background (`start_async/3`): the page
  shows the graph-based result at once, and the agent's answer, or the
  reason there is none, when it arrives.
  """

  use SkillpathWeb, :live_view

  import SkillpathWeb.CheckComponents, only: [proof_card: 1]
  import SkillpathWeb.GuardComponents, only: [guard_dock: 1]
  import SkillpathWeb.MapComponents, only: [path_map: 1]

  alias Skillpath.Coach
  alias Skillpath.Coach.{Challenge, Guidance, Verdict}
  alias Skillpath.Goals
  alias Skillpath.Goals.{Catalog, Goal, GoalSkill}
  alias Skillpath.LLM.Guard
  alias Skillpath.Paths
  alias Skillpath.Paths.PathStep
  alias Skillpath.Profiles
  alias Skillpath.Profiles.UserSkill

  @min_answer 20

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    user = Profiles.get_user!(id)

    if connected?(socket), do: Phoenix.PubSub.subscribe(Skillpath.PubSub, Guard.topic())

    {:ok,
     socket
     |> assign(:page_title, user.name)
     |> assign(:guard, Guard.status(Guard))
     |> assign(:guard_open?, false)
     |> assign(:chaos?, Application.get_env(:skillpath, :chaos_controls, false))
     |> assign(:editing_profile?, false)
     |> assign(:guidance, %{})
     |> assign(:checks, %{})
     |> assign(:proof, nil)
     |> stream_configure(:gap, dom_id: &"gap-#{&1.skill_id}")
     |> stream_configure(:steps, dom_id: &"step-#{&1.skill_id}")
     |> assign_user(user)
     |> assign_skill_form()
     |> assign_goal(Goals.get_goal(user), :profile_changed)
     |> assign_agent_status()
     |> assign_goal_skill_form()}
  end

  @tabs ~w(journey skills goal)

  @impl true
  def handle_params(params, _uri, socket) do
    tab =
      case params["tab"] do
        tab when tab in @tabs -> tab
        _ -> if socket.assigns.goal, do: "journey", else: "goal"
      end

    {:noreply, assign(socket, :tab, tab)}
  end

  ## Agent health

  @impl true
  def handle_info({:llm_guard, snapshot}, socket),
    do: {:noreply, assign(socket, :guard, snapshot)}

  @impl true
  def handle_event("toggle_guard", _params, socket) do
    {:noreply, update(socket, :guard_open?, &(not &1))}
  end

  def handle_event("set_fault", %{"fault" => name}, %{assigns: %{chaos?: true}} = socket) do
    with {:ok, fault} <- Guard.fault_named(name), do: Guard.set_fault(Guard, fault)
    {:noreply, assign(socket, :guard, Guard.status(Guard))}
  end

  def handle_event("reset_guard", _params, %{assigns: %{chaos?: true}} = socket) do
    :ok = Guard.reset(Guard)
    {:noreply, assign(socket, :guard, Guard.status(Guard))}
  end

  def handle_event(event, _params, socket) when event in ["set_fault", "reset_guard"],
    do: {:noreply, socket}

  ## Profile

  def handle_event("edit_profile", _params, socket) do
    form = socket.assigns.user |> Profiles.change_user() |> to_form()
    {:noreply, assign(socket, editing_profile?: true, profile_form: form)}
  end

  def handle_event("cancel_profile", _params, socket) do
    {:noreply, assign(socket, :editing_profile?, false)}
  end

  def handle_event("save_profile", %{"user" => params}, socket) do
    case Profiles.update_user(socket.assigns.user, params) do
      {:ok, user} ->
        {:noreply,
         socket
         |> assign(:editing_profile?, false)
         |> assign(:page_title, user.name)
         |> assign_user(user)}

      {:error, changeset} ->
        {:noreply, assign(socket, :profile_form, to_form(changeset))}
    end
  end

  ## Skills

  def handle_event("validate_skill", %{"user_skill" => params}, socket) do
    changeset = Profiles.change_user_skill(%UserSkill{}, params)
    {:noreply, assign(socket, :skill_form, to_form(changeset, action: :validate))}
  end

  def handle_event("add_skill", %{"user_skill" => params}, socket) do
    case Profiles.put_skill(socket.assigns.user, params) do
      {:ok, user_skill} ->
        {:noreply,
         socket
         |> put_flash(:info, "#{skill_name(user_skill.skill_id)} added to the profile")
         |> reload_user()
         |> assign_skill_form()}

      {:error, changeset} ->
        {:noreply, assign(socket, :skill_form, to_form(changeset))}
    end
  end

  def handle_event("set_level", %{"skill_id" => skill_id, "level" => level}, socket) do
    user_skill = Enum.find(socket.assigns.user.skills, &(to_string(&1.skill_id) == skill_id))
    attrs = %{skill_id: user_skill.skill_id, level: level, years: user_skill.years}

    case Profiles.put_skill(socket.assigns.user, attrs) do
      {:ok, _} -> {:noreply, reload_user(socket)}
      {:error, _} -> {:noreply, put_flash(socket, :error, "Could not update the level")}
    end
  end

  def handle_event("remove_skill", %{"skill_id" => skill_id}, socket) do
    :ok = Profiles.remove_skill(socket.assigns.user, String.to_integer(skill_id))
    {:noreply, reload_user(socket)}
  end

  ## Goal

  def handle_event("edit_goal", _params, socket) do
    {:noreply, assign_goal_form(socket, socket.assigns.goal || %Goal{kind: :role})}
  end

  def handle_event("cancel_goal", _params, socket) do
    {:noreply, assign(socket, :goal_form, nil)}
  end

  def handle_event("save_goal", %{"goal" => params}, socket) do
    case Goals.set_goal(socket.assigns.user, params) do
      {:ok, goal} ->
        {:noreply,
         socket
         |> assign(:goal_form, nil)
         |> put_flash(:info, "Goal saved: #{length(Goals.targets(goal))} skills found for it")
         |> assign_goal(goal, :goal_changed)
         |> ask_agent_for_skills()
         |> push_patch(to: tab_path(socket.assigns.user, "journey"))}

      {:error, changeset} ->
        {:noreply, assign(socket, :goal_form, to_form(changeset))}
    end
  end

  ## Agent

  def handle_event("ask_agent", _params, socket), do: {:noreply, ask_agent_for_skills(socket)}

  # A saved lesson opens at once; otherwise the coach writes one.
  def handle_event("guide_step", %{"skill_id" => skill_id}, socket) do
    skill_id = String.to_integer(skill_id)

    case socket.assigns.lessons do
      %{^skill_id => lesson} -> {:noreply, put_guidance(socket, skill_id, {lesson, :agent})}
      _none -> {:noreply, write_lesson(socket, skill_id)}
    end
  end

  def handle_event("new_lesson", %{"skill_id" => skill_id}, socket) do
    {:noreply, write_lesson(socket, String.to_integer(skill_id))}
  end

  def handle_event("close_guidance", %{"skill_id" => skill_id}, socket) do
    {:noreply, put_guidance(socket, String.to_integer(skill_id), nil)}
  end

  ## Checks ("Prove it")

  def handle_event("start_check", %{"skill_id" => skill_id}, socket) do
    skill_id = String.to_integer(skill_id)

    case open_step(socket, skill_id) do
      nil ->
        {:noreply, socket}

      step ->
        levels = skill_levels(socket)

        {:noreply,
         socket
         |> put_check(skill_id, :loading)
         |> start_async({:challenge, skill_id}, fn -> Coach.challenge(step, levels) end)}
    end
  end

  def handle_event(
        "submit_check",
        %{"skill_id" => skill_id, "check" => %{"answer" => answer}},
        socket
      ) do
    skill_id = String.to_integer(skill_id)

    case socket.assigns.checks[skill_id] do
      {:asking, challenge, source, _form} ->
        if String.length(String.trim(answer)) < @min_answer do
          {:noreply,
           put_flash(socket, :error, "Write a few sentences so there is something to grade")}
        else
          {:noreply,
           socket
           |> put_check(skill_id, {:grading, challenge, source, answer})
           |> start_async({:grade, skill_id}, fn -> Coach.grade(challenge, answer) end)}
        end

      _other ->
        {:noreply, socket}
    end
  end

  def handle_event("cancel_check", %{"skill_id" => skill_id}, socket) do
    {:noreply, put_check(socket, String.to_integer(skill_id), nil)}
  end

  def handle_event("dismiss_proof", _params, socket), do: {:noreply, assign(socket, :proof, nil)}

  ## Gap

  def handle_event("exclude_skill", %{"skill_id" => skill_id}, socket) do
    {:ok, _} = Goals.exclude_skill(socket.assigns.goal, String.to_integer(skill_id))
    {:noreply, reload_goal(socket, :gap_edited)}
  end

  def handle_event("restore_skill", %{"skill_id" => skill_id}, socket) do
    :ok = Goals.restore_skill(socket.assigns.goal, String.to_integer(skill_id))
    {:noreply, reload_goal(socket, :gap_edited)}
  end

  def handle_event("add_goal_skill", %{"goal_skill" => params}, socket) do
    case Goals.add_skill(socket.assigns.goal, params) do
      {:ok, goal_skill} ->
        {:noreply,
         socket
         |> put_flash(:info, "#{skill_name(goal_skill.skill_id)} added to the goal")
         |> reload_goal(:gap_edited)
         |> assign_goal_skill_form()}

      {:error, changeset} ->
        {:noreply, assign(socket, :goal_skill_form, to_form(changeset))}
    end
  end

  ## Path

  def handle_event("complete_step", %{"skill_id" => skill_id}, socket) do
    %{user: user, goal: goal} = socket.assigns
    skill_id = String.to_integer(skill_id)

    case Paths.complete_step(user, goal, skill_id) do
      {:ok, _revision} ->
        socket =
          socket
          |> assign_user(Profiles.get_user!(user.id))
          |> assign_plan()

        {:noreply,
         put_flash(socket, :info, completion_message(skill_id, socket.assigns.path.next))}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "That step is not open any more")}
    end
  end

  ## Agent results

  @impl true
  def handle_async(:agent_skills, {:ok, {asked, {:ok, suggestions, source}}}, socket) do
    %{goal: goal} = socket.assigns

    # An answer for a goal that has changed since it was asked is stale.
    if same_goal?(asked, goal) do
      {:ok, goal} = Goals.apply_suggestions(goal, suggestions)

      {:noreply,
       socket
       |> assign(:goal, goal)
       |> assign(:agent_skills, source)
       |> sync_path(:agent_suggested)}
    else
      {:noreply, socket}
    end
  end

  def handle_async(:agent_skills, {:exit, _reason}, socket) do
    {:noreply, assign(socket, :agent_skills, {:fallback, :crashed})}
  end

  def handle_async({:guidance, skill_id}, {:ok, {:ok, guidance, :agent}}, socket) do
    {:noreply,
     socket
     |> save_lesson(skill_id, guidance)
     |> put_guidance(skill_id, {guidance, :agent})}
  end

  def handle_async({:guidance, skill_id}, {:ok, {:ok, guidance, source}}, socket) do
    {:noreply, put_guidance(socket, skill_id, {guidance, source})}
  end

  def handle_async({:guidance, skill_id}, {:exit, _reason}, socket) do
    value =
      case open_step(socket, skill_id) do
        nil -> nil
        step -> {Guidance.from_graph(step), {:fallback, :crashed}}
      end

    {:noreply, put_guidance(socket, skill_id, value)}
  end

  def handle_async({:challenge, skill_id}, {:ok, {:ok, challenge, source}}, socket) do
    form = to_form(%{"answer" => ""}, as: :check)
    {:noreply, put_check(socket, skill_id, {:asking, challenge, source, form})}
  end

  def handle_async({:challenge, skill_id}, {:exit, _reason}, socket) do
    case open_step(socket, skill_id) do
      nil ->
        {:noreply, put_check(socket, skill_id, nil)}

      step ->
        form = to_form(%{"answer" => ""}, as: :check)
        value = {:asking, Challenge.from_graph(step), {:fallback, :crashed}, form}
        {:noreply, put_check(socket, skill_id, value)}
    end
  end

  def handle_async({:grade, skill_id}, {:ok, {:ok, verdict, source}}, socket) do
    {:noreply, apply_verdict(socket, skill_id, verdict, source)}
  end

  def handle_async({:grade, skill_id}, {:exit, _reason}, socket) do
    case socket.assigns.checks[skill_id] do
      {:grading, challenge, _source, answer} ->
        verdict = Verdict.from_graph(challenge, answer)
        {:noreply, apply_verdict(socket, skill_id, verdict, {:fallback, :crashed})}

      _other ->
        {:noreply, socket}
    end
  end

  # Stores the check and moves the path: a pass completes the step, a
  # partial pass raises the level by one, a fail changes nothing.
  defp apply_verdict(socket, skill_id, verdict, source) do
    %{user: user, goal: goal, checks: checks} = socket.assigns

    with {:grading, challenge, _asked_by, _answer} <- checks[skill_id],
         {:ok, _} <- Paths.record_check(user, goal, challenge, verdict, source) do
      socket =
        socket
        |> assign(:checks, Map.delete(checks, skill_id))
        |> assign_user(Profiles.get_user!(user.id))
        |> assign_plan()

      case verdict.outcome do
        :passed ->
          socket
          |> assign(:proof, {skill_id, challenge, verdict, source})
          |> put_flash(:info, completion_message(skill_id, socket.assigns.path.next))

        _partial_or_failed ->
          put_check(socket, skill_id, {:result, challenge, verdict, source})
      end
    else
      _other ->
        socket
        |> put_check(skill_id, nil)
        |> put_flash(:error, "That step is not open any more")
    end
  end

  defp ask_agent_for_skills(%{assigns: %{goal: %Goal{} = goal}} = socket) do
    socket
    |> assign(:agent_skills, :loading)
    |> start_async(:agent_skills, fn -> {goal, Coach.suggest_skills(goal)} end)
  end

  defp ask_agent_for_skills(socket), do: socket

  defp same_goal?(%Goal{id: id, title: title, description: text}, %Goal{
         id: id,
         title: title,
         description: text
       }),
       do: true

  defp same_goal?(_asked, _current), do: false

  defp assign_agent_status(%{assigns: %{goal: %Goal{} = goal}} = socket) do
    assign(socket, :agent_skills, if(Goals.agent_suggested?(goal), do: :agent, else: :graph))
  end

  defp assign_agent_status(socket), do: assign(socket, :agent_skills, :graph)

  defp write_lesson(socket, skill_id) do
    case open_step(socket, skill_id) do
      nil ->
        socket

      step ->
        levels = skill_levels(socket)

        socket
        |> put_guidance(skill_id, :loading)
        |> start_async({:guidance, skill_id}, fn -> Coach.guide_step(step, levels) end)
    end
  end

  # Only the agent's lessons are kept: the graph version is free to rebuild.
  defp save_lesson(%{assigns: %{goal: goal}} = socket, skill_id, lesson) do
    with %PathStep{} = step <- open_step(socket, skill_id),
         {:ok, _row} <- Paths.save_lesson(goal, step, lesson) do
      assign(socket, :lessons, Map.put(socket.assigns.lessons, skill_id, lesson))
    else
      _not_saved -> socket
    end
  end

  # Guidance is shown inside a streamed step, so the step is streamed
  # again for the change to appear.
  defp put_guidance(socket, skill_id, value) do
    guidance =
      if value,
        do: Map.put(socket.assigns.guidance, skill_id, value),
        else: Map.delete(socket.assigns.guidance, skill_id)

    socket = assign(socket, :guidance, guidance)

    case open_step(socket, skill_id) do
      nil -> socket
      step -> stream_insert(socket, :steps, step)
    end
  end

  defp put_check(socket, skill_id, value) do
    checks =
      if value,
        do: Map.put(socket.assigns.checks, skill_id, value),
        else: Map.delete(socket.assigns.checks, skill_id)

    socket = assign(socket, :checks, checks)

    case open_step(socket, skill_id) do
      nil -> socket
      step -> stream_insert(socket, :steps, step)
    end
  end

  defp skill_levels(socket), do: Map.new(socket.assigns.user.skills, &{&1.skill_id, &1.level})

  defp open_step(socket, skill_id),
    do: Enum.find(socket.assigns.path.open, &(&1.skill_id == skill_id))

  defp completion_message(skill_id, nil),
    do: "#{skill_name(skill_id)} done. The path is complete!"

  defp completion_message(skill_id, next),
    do: "#{skill_name(skill_id)} done. Next up: #{skill_name(next.skill_id)}"

  ## State

  defp reload_user(socket) do
    socket
    |> assign_user(Profiles.get_user!(socket.assigns.user.id))
    |> sync_path(:profile_changed)
  end

  defp reload_goal(socket, cause) do
    assign_goal(socket, Goals.get_goal(socket.assigns.user), cause)
  end

  defp assign_goal(socket, goal, cause) do
    socket
    |> assign(:goal, goal)
    |> assign(:goal_form, nil)
    |> sync_path(cause)
  end

  defp assign_goal_form(socket, goal) do
    assign(socket, :goal_form, goal |> Goals.change_goal() |> to_form())
  end

  # Re-plans and stores the path after a change, then shows it.
  defp sync_path(%{assigns: %{goal: nil}} = socket, _cause), do: assign_plan(socket)

  defp sync_path(%{assigns: %{user: user, goal: goal}} = socket, cause) do
    {:ok, _revision} = Paths.sync(user, goal, cause)
    assign_plan(socket)
  end

  defp assign_plan(%{assigns: %{goal: goal, user: user}} = socket) do
    gap = Paths.gap(user, goal)
    path = Paths.get_path(goal)

    socket
    |> assign(:gap_count, length(gap.missing))
    |> assign(:covered, gap.covered)
    |> assign(:excluded_ids, if(goal, do: Goals.excluded_ids(goal), else: []))
    |> assign(:target_ids, if(goal, do: Enum.map(Goals.targets(goal), & &1.skill_id), else: []))
    |> stream(:gap, gap.missing, reset: true)
    |> assign(:path, path)
    |> assign(:last_checks, Paths.latest_checks(goal))
    |> assign(:lessons, Paths.lessons(goal, path.open))
    |> stream(:steps, path.open, reset: true)
  end

  defp assign_goal_skill_form(socket) do
    form =
      %GoalSkill{source: :manual}
      |> Ecto.Changeset.change(target_level: 3)
      |> to_form()

    assign(socket, :goal_skill_form, form)
  end

  defp assign_user(socket, user) do
    socket
    |> assign(:user, user)
    |> assign(:owned_skill_ids, Enum.map(user.skills, & &1.skill_id))
    |> stream(:skills, user.skills, reset: true)
  end

  defp assign_skill_form(socket) do
    form = %UserSkill{} |> Profiles.change_user_skill(%{level: 3, years: 1}) |> to_form()
    assign(socket, :skill_form, form)
  end

  ## Rendering

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.link
        navigate={~p"/"}
        class="inline-flex min-h-11 items-center gap-1 text-sm text-base-content/60 hover:text-primary sm:min-h-0"
      >
        <.icon name="hero-arrow-left" class="size-4" /> People
      </.link>

      <section id="profile" class="space-y-4">
        <.profile_header
          :if={not @editing_profile?}
          user={@user}
          goal={@goal}
          path={@path}
        />

        <.form
          :if={@editing_profile?}
          for={@profile_form}
          id="profile-form"
          phx-submit="save_profile"
          class="grid gap-x-4 rounded-xl border border-base-300 bg-base-100 p-5 sm:grid-cols-2"
        >
          <.input field={@profile_form[:name]} label="Name" required />
          <.input
            field={@profile_form[:years_experience]}
            type="number"
            label="Years of experience"
            min="0"
          />
          <div class="sm:col-span-2">
            <.input field={@profile_form[:headline]} label="Headline" />
          </div>
          <div class="flex gap-2 sm:col-span-2">
            <.button variant="primary" phx-disable-with="Saving...">Save</.button>
            <.button type="button" phx-click="cancel_profile">Cancel</.button>
          </div>
        </.form>
      </section>

      <.tabs user={@user} tab={@tab} skill_count={length(@owned_skill_ids)} gap_count={@gap_count} />

      <div id="tab-journey" class={["space-y-6", @tab != "journey" && "hidden"]}>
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
        <section :if={@goal} id="path" class="flex flex-col gap-5">
          <.proof_card proof={@proof} />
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
                  :for={{id, step} <- @streams.steps}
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
                  />
                </ol>
              </div>
            </div>

            <.revision_log revisions={@path.revisions} retired={@path.retired} />
          </div>
        </section>
      </div>

      <div id="tab-skills" class={["space-y-4", @tab != "skills" && "hidden"]}>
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
              <li
                :for={{id, skill} <- @streams.skills}
                id={id}
                class="flex flex-wrap items-center justify-between gap-3 p-4"
              >
                <div class="min-w-0">
                  <p class="font-medium">{skill_name(skill.skill_id)}</p>
                  <p class="text-xs text-base-content/60">
                    <span :if={lineage(skill.skill_id)}>{lineage(skill.skill_id)} · </span>
                    {skill.years} {if skill.years == 1, do: "year", else: "years"}
                  </p>
                </div>
                <div class="flex items-center gap-3">
                  <.level_meter level={skill.level} />
                  <form id={"level-form-#{skill.skill_id}"} phx-change="set_level">
                    <input type="hidden" name="skill_id" value={skill.skill_id} />
                    <select
                      name="level"
                      aria-label="Level"
                      class="select select-sm w-36"
                    >
                      {Phoenix.HTML.Form.options_for_select(level_options(), skill.level)}
                    </select>
                  </form>
                  <button
                    type="button"
                    id={"remove-skill-#{skill.skill_id}"}
                    phx-click="remove_skill"
                    phx-value-skill_id={skill.skill_id}
                    class="btn btn-ghost btn-sm btn-square"
                    aria-label={"Remove #{skill_name(skill.skill_id)}"}
                  >
                    <.icon name="hero-trash" class="size-4" />
                  </button>
                </div>
              </li>
            </ul>
          </div>

          <div class="h-fit rounded-xl border border-base-300 bg-base-100 p-5">
            <h2 class="mb-3 font-medium">Add a skill</h2>
            <.form
              for={@skill_form}
              id="add-skill-form"
              phx-change="validate_skill"
              phx-submit="add_skill"
            >
              <.input
                field={@skill_form[:skill_id]}
                type="select"
                label="Skill"
                prompt="Choose a skill"
                options={grouped_options(@owned_skill_ids)}
                required
              />
              <.input
                field={@skill_form[:level]}
                type="select"
                label="Level"
                options={level_options()}
              />
              <.input field={@skill_form[:years]} type="number" label="Years using it" min="0" />
              <.button class="btn btn-primary w-full" phx-disable-with="Adding...">
                Add skill
              </.button>
            </.form>
          </div>
        </div>
      </div>

      <div id="tab-goal" class={["space-y-8", @tab != "goal" && "hidden"]}>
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
            phx-submit="save_goal"
            class="grid gap-x-4 rounded-xl border border-base-300 bg-base-100 p-5 sm:grid-cols-[12rem_1fr]"
          >
            <.input field={@goal_form[:kind]} type="select" label="Kind" options={kind_options()} />
            <.input
              field={@goal_form[:title]}
              label="Goal"
              placeholder="DevOps engineer, a Next.js shop, learn Go..."
              list="role-names"
              required
            />
            <datalist id="role-names">
              <option :for={name <- Catalog.names()} value={name} />
            </datalist>
            <div class="sm:col-span-2">
              <.input
                field={@goal_form[:description]}
                type="textarea"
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
              {@gap_count} {if @gap_count == 1, do: "skill", else: "skills"} to learn · {length(
                @covered
              )} already covered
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
                Nothing missing. Your profile already covers this goal.
              </li>
              <.gap_row :for={{id, item} <- @streams.gap} id={id} item={item} />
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
                    options={grouped_options(@target_ids)}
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

      <.guard_dock guard={@guard} open={@guard_open?} chaos={@chaos?} />
    </Layouts.app>
    """
  end

  attr :user, :map, required: true
  attr :goal, :any, required: true
  attr :path, :map, required: true

  defp profile_header(assigns) do
    ~H"""
    <div class="flex flex-wrap items-center justify-between gap-6 rounded-3xl border border-base-300 bg-gradient-to-br from-primary/10 via-base-100 to-secondary/10 p-5 sm:p-7">
      <div class="flex min-w-0 items-center gap-4">
        <span class="grid size-14 shrink-0 place-items-center rounded-2xl bg-primary text-xl font-semibold text-primary-content shadow-lg shadow-primary/20 sm:size-16">
          {initials(@user.name)}
        </span>
        <div class="min-w-0 space-y-1">
          <h1 class="truncate text-2xl font-semibold tracking-tight sm:text-3xl">{@user.name}</h1>
          <p class="text-sm text-base-content/70">
            {@user.headline || "No headline yet"} · {@user.years_experience} years of experience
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

  attr :percent, :integer, required: true

  defp progress_ring(assigns) do
    ~H"""
    <div class="relative size-16" title={"#{@percent}% of the path done"}>
      <svg viewBox="0 0 36 36" class="size-16 -rotate-90">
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
  attr :skill_count, :integer, required: true
  attr :gap_count, :integer, required: true

  defp tabs(assigns) do
    ~H"""
    <nav
      id="tabs"
      class="sticky top-0 z-30 -mx-4 flex gap-1 overflow-x-auto border-b border-base-300 bg-base-200/90 px-4 backdrop-blur sm:mx-0 sm:px-0"
    >
      <.link
        :for={
          {key, label, icon, count} <- [
            {"journey", "Journey", "hero-map", nil},
            {"skills", "My skills", "hero-user", @skill_count},
            {"goal", "Goal", "hero-flag", @gap_count}
          ]
        }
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
        <span :if={count} class="badge badge-sm badge-ghost tabular-nums">{count}</span>
      </.link>
    </nav>
    """
  end

  defp tab_path(user, "journey"), do: ~p"/users/#{user}"
  defp tab_path(user, tab), do: ~p"/users/#{user}?#{[tab: tab]}"

  defp initials(name) do
    name
    |> String.split()
    |> Enum.take(2)
    |> Enum.map_join(&String.first/1)
    |> String.upcase()
  end
end
