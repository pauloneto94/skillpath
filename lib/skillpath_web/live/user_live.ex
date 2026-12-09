defmodule SkillpathWeb.UserLive do
  @moduledoc """
  One person's page, in three tabs: the journey along their path, their
  skills, and their goal with the gap. Events call the contexts and the
  page re-reads what changed; the markup lives in the components.

  The agent runs in the background (`start_async/3`): the page shows the
  graph-based result at once, and the agent's answer, or the reason
  there is none, when it arrives. Every async result has an exit clause,
  so a crashed task falls back to the graph too.
  """

  use SkillpathWeb, :live_view

  import SkillpathWeb.GuardComponents, only: [guard_dock: 1]
  import SkillpathWeb.PathComponents, only: [journey_tab: 1]
  import SkillpathWeb.ProfileComponents

  alias Skillpath.Coach
  alias Skillpath.Coach.{Challenge, Guidance, Verdict}
  alias Skillpath.Goals
  alias Skillpath.Goals.{Goal, GoalSkill}
  alias Skillpath.Graph
  alias Skillpath.LLM
  alias Skillpath.LLM.Guard
  alias Skillpath.Paths
  alias Skillpath.Paths.PathStep
  alias Skillpath.Profiles
  alias Skillpath.Profiles.UserSkill

  # Events whose target is one skill, named by a `skill_id` from the page.
  @skill_events ~w(set_level remove_skill guide_step new_lesson close_guidance
                   start_check submit_check cancel_check exclude_skill restore_skill
                   complete_step)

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
     |> assign(goal: Goals.get_goal(user), goal_form: nil)
     |> plan_on_mount()
     |> assign_agent_status()
     |> assign_goal_skill_form()}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    tab =
      case params["tab"] do
        tab when is_binary(tab) -> if tab in tab_names(), do: tab, else: default_tab(socket)
        _none -> default_tab(socket)
      end

    {:noreply, assign(socket, :tab, tab)}
  end

  defp default_tab(%{assigns: %{goal: nil}}), do: "goal"
  defp default_tab(_socket), do: "journey"

  ## Agent health

  @impl true
  def handle_info({:llm_guard, snapshot}, socket),
    do: {:noreply, assign(socket, :guard, snapshot)}

  @impl true
  def handle_event("toggle_guard", _params, socket) do
    {:noreply, update(socket, :guard_open?, &(not &1))}
  end

  # Fault injection is a demo tool: the server ignores it unless enabled.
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

  # The skill id is parsed once, here. A stale or forged id is ignored
  # rather than taking the page down.
  def handle_event(event, %{"skill_id" => raw} = params, socket) when event in @skill_events do
    case Integer.parse(raw) do
      {skill_id, ""} -> on_skill(event, skill_id, params, socket)
      _invalid -> {:noreply, socket}
    end
  end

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
         |> assign(editing_profile?: false, page_title: user.name)
         |> assign_user(user)}

      {:error, changeset} ->
        {:noreply, assign(socket, :profile_form, to_form(changeset))}
    end
  end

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

  ## Goal

  def handle_event("edit_goal", _params, socket) do
    {:noreply, assign_goal_form(socket, socket.assigns.goal || %Goal{kind: :role})}
  end

  # Only the kind changes what the form shows (title suggestions), so
  # nothing is validated or saved until submit.
  def handle_event("change_goal", %{"goal" => params}, socket) do
    form = (socket.assigns.goal || %Goal{}) |> Goals.change_goal(params) |> to_form()
    {:noreply, assign(socket, :goal_form, form)}
  end

  def handle_event(
        "pick_goal_title",
        %{"title" => title},
        %{assigns: %{goal_form: form}} = socket
      )
      when not is_nil(form) do
    params = Map.put(form.params, "title", title)
    handle_event("change_goal", %{"goal" => params}, socket)
  end

  def handle_event("cancel_goal", _params, socket) do
    {:noreply, assign(socket, :goal_form, nil)}
  end

  def handle_event("save_goal", %{"goal" => params}, socket) do
    case Goals.set_goal(socket.assigns.user, params) do
      {:ok, goal} ->
        socket = assign_goal(socket, goal, :goal_changed)
        found = quantity(length(socket.assigns.target_ids), "skill")

        {:noreply,
         socket
         |> put_flash(:info, "Goal saved: #{found} found in the graph. Asking the AI for more...")
         |> ask_agent_for_skills()
         |> push_patch(to: tab_path(socket.assigns.user, "journey"))}

      {:error, changeset} ->
        {:noreply, assign(socket, :goal_form, to_form(changeset))}
    end
  end

  def handle_event("ask_agent", _params, socket), do: {:noreply, ask_agent_for_skills(socket)}

  def handle_event(
        "add_goal_skill",
        %{"goal_skill" => params},
        %{assigns: %{goal: %Goal{} = goal}} = socket
      ) do
    case Goals.add_skill(goal, params) do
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

  def handle_event("add_goal_skill", _params, socket), do: {:noreply, socket}

  def handle_event("dismiss_proof", _params, socket), do: {:noreply, assign(socket, :proof, nil)}

  ## Events on one skill

  defp on_skill("set_level", skill_id, %{"level" => level}, socket) do
    case Profiles.set_level(socket.assigns.user, skill_id, level) do
      {:ok, _user_skill} ->
        {:noreply, reload_user(socket)}

      {:error, _reason} ->
        {:noreply, socket |> put_flash(:error, "Could not update the level") |> reload_user()}
    end
  end

  defp on_skill("remove_skill", skill_id, _params, socket) do
    :ok = Profiles.remove_skill(socket.assigns.user, skill_id)
    {:noreply, reload_user(socket)}
  end

  # A saved lesson opens at once; otherwise the coach writes one.
  defp on_skill("guide_step", skill_id, _params, socket) do
    case socket.assigns.lessons do
      %{^skill_id => lesson} -> {:noreply, put_guidance(socket, skill_id, {lesson, :agent})}
      _none -> {:noreply, write_lesson(socket, skill_id)}
    end
  end

  defp on_skill("new_lesson", skill_id, _params, socket),
    do: {:noreply, write_lesson(socket, skill_id)}

  defp on_skill("close_guidance", skill_id, _params, socket),
    do: {:noreply, put_guidance(socket, skill_id, nil)}

  defp on_skill("start_check", skill_id, _params, socket) do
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

  defp on_skill("submit_check", skill_id, %{"check" => %{"answer" => answer}}, socket) do
    case socket.assigns.checks[skill_id] do
      {:asking, challenge, source, _form} ->
        if Coach.gradable?(answer) do
          {:noreply,
           socket
           |> put_check(skill_id, {:grading, challenge, source, answer})
           |> start_async({:grade, skill_id}, fn -> Coach.grade(challenge, answer) end)}
        else
          error = {"Write a few sentences so there is something to grade", []}
          form = to_form(%{"answer" => answer}, as: :check, errors: [answer: error])
          {:noreply, put_check(socket, skill_id, {:asking, challenge, source, form})}
        end

      _other ->
        {:noreply, socket}
    end
  end

  defp on_skill("cancel_check", skill_id, _params, socket),
    do: {:noreply, put_check(socket, skill_id, nil)}

  defp on_skill("exclude_skill", skill_id, _params, %{assigns: %{goal: %Goal{} = goal}} = socket) do
    case Goals.exclude_skill(goal, skill_id) do
      {:ok, _goal_skill} -> {:noreply, reload_goal(socket, :gap_edited)}
      {:error, _changeset} -> {:noreply, socket}
    end
  end

  defp on_skill("restore_skill", skill_id, _params, %{assigns: %{goal: %Goal{} = goal}} = socket) do
    :ok = Goals.restore_skill(goal, skill_id)
    {:noreply, reload_goal(socket, :gap_edited)}
  end

  defp on_skill("complete_step", skill_id, _params, %{assigns: %{goal: %Goal{} = goal}} = socket) do
    case Paths.complete_step(socket.assigns.user, goal, skill_id) do
      {:ok, _revision} ->
        socket = refresh(socket)
        message = completion_message(skill_id, socket.assigns.path.next)
        {:noreply, put_flash(socket, :info, message)}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "That step is not open any more")}
    end
  end

  # Without a goal there is no gap or path to change.
  defp on_skill(_event, _skill_id, _params, socket), do: {:noreply, socket}

  ## Agent results

  @impl true
  def handle_async(:agent_skills, {:ok, {asked, {:ok, suggestions, source}}}, socket) do
    # An answer for a goal that has changed since it was asked is stale.
    before = socket.assigns.target_ids

    with true <- same_goal?(asked, socket.assigns.goal),
         {:ok, goal} <- Goals.apply_suggestions(socket.assigns.goal, suggestions) do
      socket =
        socket
        |> assign(goal: goal, agent_skills: source)
        |> sync_path(:agent_suggested)

      {:noreply, put_flash(socket, :info, agent_result_message(source, before, socket))}
    else
      _stale_or_failed -> {:noreply, socket}
    end
  end

  def handle_async(:agent_skills, {:exit, _reason}, socket) do
    source = {:fallback, :crashed}

    {:noreply,
     socket
     |> assign(:agent_skills, source)
     |> put_flash(:info, agent_result_message(source, [], socket))}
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
    {:noreply, put_check(socket, skill_id, {:asking, challenge, source, answer_form()})}
  end

  def handle_async({:challenge, skill_id}, {:exit, _reason}, socket) do
    value =
      case open_step(socket, skill_id) do
        nil -> nil
        step -> {:asking, Challenge.from_graph(step), {:fallback, :crashed}, answer_form()}
      end

    {:noreply, put_check(socket, skill_id, value)}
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

  # Stores the check (the context moves the path: a pass completes the
  # step, partial credit raises the level by one, a fail changes
  # nothing), then shows the outcome.
  defp apply_verdict(socket, skill_id, verdict, source) do
    %{user: user, goal: goal, checks: checks} = socket.assigns

    with {:grading, challenge, _asked_by, _answer} <- checks[skill_id],
         {:ok, _check} <- Paths.record_check(user, goal, challenge, verdict, source) do
      socket = socket |> assign(:checks, Map.delete(checks, skill_id)) |> refresh()

      case verdict.outcome do
        :passed ->
          socket
          |> assign(:proof, {skill_id, challenge, verdict, source})
          |> put_flash(:info, completion_message(skill_id, socket.assigns.path.next))

        _partial_or_failed ->
          put_check(socket, skill_id, {:result, challenge, verdict, source})
      end
    else
      _not_open ->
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

  # One line saying what the agent's answer changed, so a path that
  # grows a few seconds after saving the goal does not come as a surprise.
  defp agent_result_message(:agent, before, socket) do
    case socket.assigns.target_ids -- before do
      [] -> "The AI checked your goal and found no new skills."
      added -> "The AI added #{quantity(length(added), "skill")} to your goal: #{names(added)}."
    end
  end

  defp agent_result_message({:fallback, reason}, _before, _socket) do
    "The AI could not answer (#{LLM.describe_error(reason)}), so the skills come from the graph."
  end

  defp names(ids) do
    case Graph.names(ids) do
      names when length(names) <= 3 -> Enum.join(names, ", ")
      [a, b, c | rest] -> "#{a}, #{b}, #{c} and #{length(rest)} more"
    end
  end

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

  defp put_guidance(socket, skill_id, value),
    do: put_step_state(socket, :guidance, skill_id, value)

  defp put_check(socket, skill_id, value), do: put_step_state(socket, :checks, skill_id, value)

  # Lessons and checks are shown inside a streamed step, so the step is
  # streamed again for the change to appear. A step that is no longer
  # open (finished in the meantime) keeps no state.
  defp put_step_state(socket, key, skill_id, value) do
    case open_step(socket, skill_id) do
      nil ->
        update(socket, key, &Map.delete(&1, skill_id))

      step ->
        states = Map.fetch!(socket.assigns, key)

        states =
          if value, do: Map.put(states, skill_id, value), else: Map.delete(states, skill_id)

        socket
        |> assign(key, states)
        |> stream_insert(:steps, step)
    end
  end

  defp answer_form, do: to_form(%{"answer" => ""}, as: :check)

  defp skill_levels(socket), do: Map.new(socket.assigns.user.skills, &{&1.skill_id, &1.level})

  defp open_step(socket, skill_id),
    do: Enum.find(socket.assigns.path.open, &(&1.skill_id == skill_id))

  defp completion_message(skill_id, nil),
    do: "#{skill_name(skill_id)} done. The path is complete!"

  defp completion_message(skill_id, next),
    do: "#{skill_name(skill_id)} done. Next up: #{skill_name(next.skill_id)}"

  ## State

  # The first (static) render only reads. The connected mount re-plans,
  # in case the profile changed since the path was stored.
  defp plan_on_mount(socket) do
    if connected?(socket), do: sync_path(socket, :profile_changed), else: assign_plan(socket)
  end

  defp reload_user(socket) do
    socket
    |> assign_user(Profiles.get_user!(socket.assigns.user.id))
    |> sync_path(:profile_changed)
  end

  # After a change the context has already stored: read the person and the plan again.
  defp refresh(socket) do
    socket
    |> assign_user(Profiles.get_user!(socket.assigns.user.id))
    |> assign_plan()
  end

  defp reload_goal(socket, cause) do
    assign_goal(socket, Goals.get_goal(socket.assigns.user), cause)
  end

  defp assign_goal(socket, goal, cause) do
    socket
    |> assign(goal: goal, goal_form: nil)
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
    overview = Paths.overview(user, goal)

    socket
    |> assign(
      gap_count: length(overview.gap.missing),
      covered: overview.gap.covered,
      excluded_ids: overview.excluded_ids,
      target_ids: overview.target_ids,
      goal_skill_options: grouped_options(overview.target_ids),
      path: overview.path,
      last_checks: overview.last_checks,
      lessons: overview.lessons
    )
    |> stream(:gap, overview.gap.missing, reset: true)
    |> stream(:steps, overview.path.open, reset: true)
  end

  defp assign_goal_skill_form(socket) do
    form =
      %GoalSkill{source: :manual}
      |> Ecto.Changeset.change(target_level: 3)
      |> to_form()

    assign(socket, :goal_skill_form, form)
  end

  defp assign_user(socket, user) do
    owned = Enum.map(user.skills, & &1.skill_id)

    socket
    |> assign(user: user, skill_count: length(owned), skill_options: grouped_options(owned))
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
        <.profile_header :if={not @editing_profile?} user={@user} goal={@goal} path={@path} />
        <.profile_form :if={@editing_profile?} form={@profile_form} />
      </section>

      <.tabs user={@user} tab={@tab} counts={%{"skills" => @skill_count, "goal" => @gap_count}} />

      <.journey_tab
        hidden={@tab != "journey"}
        user={@user}
        goal={@goal}
        path={@path}
        no_targets={@target_ids == []}
        agent_skills={@agent_skills}
        proof={@proof}
        steps={@streams.steps}
        guidance={@guidance}
        checks={@checks}
        lessons={@lessons}
        last_checks={@last_checks}
      />

      <.skills_tab
        hidden={@tab != "skills"}
        skills={@streams.skills}
        form={@skill_form}
        skill_options={@skill_options}
      />

      <.goal_tab
        hidden={@tab != "goal"}
        goal={@goal}
        goal_form={@goal_form}
        gap={@streams.gap}
        gap_count={@gap_count}
        covered={@covered}
        no_targets={@target_ids == []}
        excluded_ids={@excluded_ids}
        skill_options={@goal_skill_options}
        agent_skills={@agent_skills}
        goal_skill_form={@goal_skill_form}
      />

      <.guard_dock guard={@guard} open={@guard_open?} chaos={@chaos?} />
    </Layouts.app>
    """
  end
end
