defmodule SkillpathWeb.UserLive do
  @moduledoc """
  One person's page: their skill profile. Goal, gap and learning path
  are added to this page in later steps.
  """

  use SkillpathWeb, :live_view

  alias Skillpath.Profiles
  alias Skillpath.Profiles.UserSkill

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    user = Profiles.get_user!(id)

    {:ok,
     socket
     |> assign(:page_title, user.name)
     |> assign(:editing_profile?, false)
     |> assign_user(user)
     |> assign_skill_form()}
  end

  ## Profile

  @impl true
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

  defp reload_user(socket), do: assign_user(socket, Profiles.get_user!(socket.assigns.user.id))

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
        class="inline-flex items-center gap-1 text-sm text-base-content/60 hover:text-primary"
      >
        <.icon name="hero-arrow-left" class="size-4" /> People
      </.link>

      <section id="profile" class="space-y-6">
        <.profile_header
          :if={not @editing_profile?}
          user={@user}
          skill_count={length(@owned_skill_ids)}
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
              <.button variant="primary" class="w-full" phx-disable-with="Adding...">
                Add skill
              </.button>
            </.form>
          </div>
        </div>
      </section>
    </Layouts.app>
    """
  end

  attr :user, :map, required: true
  attr :skill_count, :integer, required: true

  defp profile_header(assigns) do
    ~H"""
    <div class="flex flex-wrap items-start justify-between gap-4">
      <div class="space-y-1">
        <h1 class="text-3xl font-semibold tracking-tight">{@user.name}</h1>
        <p class="text-base-content/70">
          {@user.headline || "No headline yet"} · {@user.years_experience} years of experience · {@skill_count} skills
        </p>
      </div>
      <.button id="edit-profile" phx-click="edit_profile">
        <.icon name="hero-pencil-square" class="size-4" /> Edit profile
      </.button>
    </div>
    """
  end
end
