defmodule SkillpathWeb.UserIndexLive do
  @moduledoc "Lists people and creates new profiles."

  use SkillpathWeb, :live_view

  import SkillpathWeb.ProfileComponents, only: [initials: 1]

  alias Skillpath.{Paths, Profiles}
  alias Skillpath.Profiles.User

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "People")
     |> assign(:form, to_form(Profiles.change_user(%User{})))
     |> stream(:users, Paths.people())}
  end

  @impl true
  def handle_event("validate", %{"user" => params}, socket) do
    changeset = Profiles.change_user(%User{}, params)
    {:noreply, assign(socket, :form, to_form(changeset, action: :validate))}
  end

  def handle_event("create", %{"user" => params}, socket) do
    case Profiles.create_user(params) do
      {:ok, user} ->
        {:noreply, push_navigate(socket, to: ~p"/users/#{user}")}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <section class="space-y-3 rounded-3xl border border-base-300 bg-gradient-to-br from-primary/10 via-base-100 to-secondary/10 p-6 sm:p-10">
        <h1 class="text-3xl font-semibold tracking-tight sm:text-4xl">
          Where do you want to go next?
        </h1>
        <p class="max-w-2xl text-base-content/70">
          Tell us what you know and where you want to be. Skillpath maps the gap on a skill graph,
          lays out the path, and an AI coach checks each step before it counts.
        </p>
        <ol class="flex flex-wrap gap-x-6 gap-y-2 pt-2 text-sm text-base-content/80">
          <li class="flex items-center gap-2">
            <span class="grid size-6 place-items-center rounded-full bg-primary text-xs font-semibold text-primary-content">1</span>
            Add your skills
          </li>
          <li class="flex items-center gap-2">
            <span class="grid size-6 place-items-center rounded-full bg-primary text-xs font-semibold text-primary-content">2</span>
            Pick a goal
          </li>
          <li class="flex items-center gap-2">
            <span class="grid size-6 place-items-center rounded-full bg-primary text-xs font-semibold text-primary-content">3</span>
            Prove each step
          </li>
        </ol>
      </section>

      <div class="grid gap-8 md:grid-cols-[1fr_20rem]">
        <section class="space-y-3">
          <h2 class="text-sm font-medium uppercase tracking-wide text-base-content/60">People</h2>
          <ul id="users" phx-update="stream" class="space-y-2">
            <li
              id="users-empty"
              class="hidden only:block rounded-xl border border-dashed border-base-300 p-6 text-center text-base-content/60"
            >
              No profiles yet. Create the first one.
            </li>
            <li :for={{id, %{user: user, goal: goal, progress: progress}} <- @streams.users} id={id}>
              <.link
                navigate={~p"/users/#{user}"}
                class="group flex items-center gap-4 rounded-2xl border border-base-300 bg-base-100 p-4 transition hover:-translate-y-0.5 hover:border-primary/50 hover:shadow-lg hover:shadow-primary/5"
              >
                <span class="grid size-12 shrink-0 place-items-center rounded-xl bg-primary/10 font-semibold text-primary transition group-hover:bg-primary group-hover:text-primary-content">
                  {initials(user.name)}
                </span>
                <div class="min-w-0 flex-1 space-y-1.5">
                  <div class="flex flex-wrap items-baseline justify-between gap-x-3">
                    <p class="font-medium">{user.name}</p>
                    <p class="text-xs text-base-content/60">{length(user.skills)} skills</p>
                  </div>
                  <p class="truncate text-sm text-base-content/60">
                    <%= if goal do %>
                      <.icon name="hero-flag" class="size-3.5 text-primary" /> {goal.title}
                    <% else %>
                      {user.headline || "No goal yet"}
                    <% end %>
                  </p>
                  <div :if={goal} class="flex items-center gap-2">
                    <div
                      class="h-1.5 flex-1 overflow-hidden rounded-full bg-base-300"
                      role="progressbar"
                      aria-label={"Progress toward #{goal.title}"}
                      aria-valuemin="0"
                      aria-valuemax="100"
                      aria-valuenow={progress.percent}
                    >
                      <div
                        class="h-full rounded-full bg-gradient-to-r from-primary to-secondary"
                        style={"width: #{progress.percent}%"}
                      />
                    </div>
                    <span class="text-xs tabular-nums text-base-content/60">
                      {progress.percent}%
                    </span>
                  </div>
                </div>
                <.icon
                  name="hero-chevron-right"
                  class="size-5 shrink-0 text-base-content/40 transition group-hover:translate-x-0.5 group-hover:text-primary"
                />
              </.link>
            </li>
          </ul>
        </section>

        <section class="h-fit rounded-xl border border-base-300 bg-base-100 p-5">
          <h2 class="mb-3 font-medium">New profile</h2>
          <.form for={@form} id="new-user-form" phx-change="validate" phx-submit="create">
            <.input field={@form[:name]} label="Name" placeholder="Alex Doe" required />
            <.input field={@form[:headline]} label="Headline" placeholder="PHP backend developer" />
            <.input
              field={@form[:years_experience]}
              type="number"
              label="Years of experience"
              min="0"
            />
            <.button class="btn btn-primary w-full" phx-disable-with="Creating...">
              Create profile
            </.button>
          </.form>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
