defmodule Skillpath.Demo do
  @moduledoc """
  Fictional people for trying the app: each has a profile, a goal and,
  for some, a few finished steps, so every screen has something to show.

  The names and careers are invented. Run with `mix run
  priv/repo/seeds.exs` (part of `mix setup`); it does nothing when there
  are users already.
  """

  alias Skillpath.{Goals, Graph, Paths, Profiles, Repo}

  @people [
    %{
      user: %{
        name: "Lena Ortiz",
        headline: "PHP developer moving to full-stack JavaScript",
        years_experience: 6
      },
      skills: %{
        "PHP" => {5, 6},
        "Laravel" => {4, 4},
        "MySQL" => {4, 6},
        "JavaScript" => {3, 4},
        "HTML" => {4, 6},
        "CSS" => {3, 6},
        "Git" => {4, 6},
        "Vue.js" => {2, 1}
      },
      goal: %{
        kind: :role,
        title: "Full-stack developer",
        description: "I want to work on React and Next.js products, deployed on AWS."
      },
      done_steps: 1
    },
    %{
      user: %{
        name: "Theo Brandt",
        headline: "Frontend developer curious about infrastructure",
        years_experience: 4
      },
      skills: %{
        "JavaScript" => {4, 4},
        "TypeScript" => {4, 3},
        "React.js" => {4, 3},
        "HTML" => {4, 4},
        "CSS" => {4, 4},
        "Vite" => {3, 2},
        "Jest" => {3, 2},
        "Git" => {3, 4}
      },
      goal: %{kind: :role, title: "DevOps engineer", description: nil},
      done_steps: 0
    },
    %{
      user: %{name: "Ines Moura", headline: "Data analyst", years_experience: 3},
      skills: %{
        "Python" => {3, 2},
        "SQL" => {4, 3},
        "Pandas" => {3, 2},
        "Data Analytics" => {4, 3},
        "Microsoft Power BI" => {4, 3},
        "PostgreSQL" => {2, 1}
      },
      goal: %{
        kind: :project,
        title: "A RAG assistant over our internal docs",
        description:
          "A chatbot that answers questions from our docs, served with FastAPI and Docker."
      },
      done_steps: 2
    },
    %{
      user: %{name: "Sam Okafor", headline: "Java backend engineer", years_experience: 8},
      skills: %{
        "Java" => {5, 8},
        "Spring Boot" => {5, 6},
        "Microservices" => {4, 5},
        "REST API" => {4, 7},
        "PostgreSQL" => {4, 6},
        "Docker" => {3, 4},
        "Git" => {4, 8}
      },
      goal: %{
        kind: :stack,
        title: "Learn Golang",
        description: "Rewrite one of our Spring Boot microservices in Golang."
      },
      done_steps: 0
    }
  ]

  @doc "The demo people, as data."
  @spec people() :: [map()]
  def people, do: @people

  @doc """
  Creates the demo people unless the database already has users.
  Returns how many were created. All of them are created in one
  transaction, so a failure leaves no half-seeded database behind.
  """
  @spec seed!() :: {:ok, non_neg_integer()} | :skipped
  def seed! do
    if Profiles.any_users?() do
      :skipped
    else
      Repo.transact(fn ->
        Enum.each(@people, &create_person!/1)
        {:ok, length(@people)}
      end)
    end
  end

  defp create_person!(person) do
    {:ok, user} = Profiles.create_user(person.user)

    for {name, {level, years}} <- person.skills do
      {:ok, skill} = Graph.fetch_by_name(name)
      {:ok, _} = Profiles.put_skill(user, %{skill_id: skill.id, level: level, years: years})
    end

    {:ok, goal} = Goals.set_goal(user, person.goal)
    {:ok, _} = Paths.sync(user, goal, :goal_changed)

    for _ <- 1..person.done_steps//1 do
      %{next: step} = Paths.get_path(goal)
      {:ok, _} = Paths.complete_step(user, goal, step.skill_id)
    end

    user
  end
end
