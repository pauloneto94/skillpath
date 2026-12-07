defmodule SkillpathWeb.UserIndexLive do
  @moduledoc "Lists people and creates new profiles."

  use SkillpathWeb, :live_view

  alias Skillpath.Profiles
  alias Skillpath.Profiles.User

  @impl true
  def mount(_params, _session, socket) do
    users = Profiles.list_users()

    {:ok,
     socket
     |> assign(:page_title, "People")
     |> assign(:form, to_form(Profiles.change_user(%User{})))
     |> stream(:users, users)}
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
      <section class="space-y-2">
        <h1 class="text-3xl font-semibold tracking-tight">Where do you want to go next?</h1>
        <p class="text-base-content/70">
          Describe what you know, pick a goal, and get a learning path built on the skill graph.
        </p>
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
            <li :for={{id, user} <- @streams.users} id={id}>
              <.link
                navigate={~p"/users/#{user}"}
                class="group flex items-center justify-between rounded-xl border border-base-300 bg-base-100 p-4 transition hover:border-primary hover:shadow-sm"
              >
                <div>
                  <p class="font-medium">{user.name}</p>
                  <p class="text-sm text-base-content/60">
                    {user.headline || "No headline"} · {length(user.skills)} skills
                  </p>
                </div>
                <.icon
                  name="hero-chevron-right"
                  class="size-5 text-base-content/40 transition group-hover:translate-x-0.5 group-hover:text-primary"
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
            <.button variant="primary" class="w-full" phx-disable-with="Creating...">
              Create profile
            </.button>
          </.form>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
