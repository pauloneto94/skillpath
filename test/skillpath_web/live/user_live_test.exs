defmodule SkillpathWeb.UserLiveTest do
  use SkillpathWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Skillpath.ProfilesFixtures

  alias Skillpath.{Goals, Paths, Profiles}

  @php 1
  @laravel 4
  @javascript 7

  @lesson %{
    "summary" => "Start with the language itself.",
    "bridge" => "",
    "concepts" => [
      %{
        "name" => "Functions",
        "explanation" => "Functions are values.",
        "example" => "const add = (a, b) => a + b",
        "example_is_code" => true
      },
      %{"name" => "Arrays", "explanation" => "Arrays hold lists.", "example" => ""}
    ],
    "walkthrough" => [],
    "pitfalls" => [],
    "exercise" => "Write ten small functions",
    "actions" => [],
    "resources" => [],
    "done_when" => "You can read most JavaScript code."
  }
  @node 33
  @next 113
  @docker 13

  setup do
    %{user: user_fixture(%{name: "Ann"})}
  end

  describe "tabs" do
    test "without a goal the page opens on the goal tab", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/users/#{user}")
      assert has_element?(view, "#tab-link-goal[aria-current=page]")
      assert has_element?(view, "#tab-journey.hidden")
      refute has_element?(view, "#tab-goal.hidden")
    end

    test "the tab is kept in the URL, and saving a goal shows the journey",
         %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/users/#{user}?tab=skills")
      refute has_element?(view, "#tab-skills.hidden")

      view |> element("#tab-link-goal") |> render_click()
      assert_patch(view, ~p"/users/#{user}?tab=goal")

      view |> element("#set-goal") |> render_click()

      view
      |> form("#goal-form", goal: %{kind: "project", title: "Ship a Next.js app"})
      |> render_submit()

      assert_patch(view, ~p"/users/#{user}")
      refute has_element?(view, "#tab-journey.hidden")
      assert has_element?(view, "#path-steps li[id^=step-]")
    end
  end

  test "adds a skill to the profile", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/users/#{user}")

    view
    |> form("#add-skill-form", user_skill: %{skill_id: @php, level: 5, years: 6})
    |> render_submit()

    assert has_element?(view, "#skills li", "PHP")
    assert Profiles.skill_levels(user) == %{@php => 5}
  end

  test "changes the level of a skill", %{conn: conn, user: user} do
    with_skills(user, %{@php => 2})
    {:ok, view, _html} = live(conn, ~p"/users/#{user}")

    view
    |> form("#level-form-#{@php}", %{"level" => "4"})
    |> render_change(%{"skill_id" => "#{@php}"})

    assert Profiles.skill_levels(user) == %{@php => 4}
  end

  test "a level change for a skill that is gone reloads the profile", %{conn: conn, user: user} do
    with_skills(user, %{@php => 2})
    {:ok, view, _html} = live(conn, ~p"/users/#{user}")
    :ok = Profiles.remove_skill(user, @php)

    view
    |> form("#level-form-#{@php}", %{"level" => "4"})
    |> render_change(%{"skill_id" => "#{@php}"})

    assert has_element?(view, "#flash-error", "Could not update the level")
    refute has_element?(view, "#remove-skill-#{@php}")
  end

  test "an event with a malformed skill id is ignored", %{conn: conn, user: user} do
    with_skills(user, %{@php => 2})
    {:ok, view, _html} = live(conn, ~p"/users/#{user}")

    for event <- ~w(remove_skill complete_step exclude_skill guide_step start_check) do
      render_hook(view, event, %{"skill_id" => "7; drop"})
    end

    assert Profiles.skill_levels(user) == %{@php => 2}
    assert has_element?(view, "#remove-skill-#{@php}")
  end

  test "the first, static render does not write; the connected one re-plans",
       %{conn: conn, user: user} do
    {:ok, goal} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
    {:ok, _} = Paths.sync(user, goal, :goal_changed)
    with_skills(user, %{@javascript => 5})
    revisions = fn -> length(Paths.get_path(goal).revisions) end

    before = revisions.()
    assert conn |> get(~p"/users/#{user}") |> html_response(200) =~ "Journey"
    assert revisions.() == before

    {:ok, _view, _html} = live(conn, ~p"/users/#{user}")
    assert revisions.() == before + 1
  end

  test "removes a skill", %{conn: conn, user: user} do
    with_skills(user, %{@php => 5, @laravel => 4})
    {:ok, view, _html} = live(conn, ~p"/users/#{user}")

    view |> element("#remove-skill-#{@laravel}") |> render_click()

    refute has_element?(view, "#remove-skill-#{@laravel}")
    assert Profiles.skill_levels(user) == %{@php => 5}
  end

  test "edits the profile", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/users/#{user}")

    view |> element("#edit-profile") |> render_click()

    view
    |> form("#profile-form", user: %{headline: "PHP developer", years_experience: 7})
    |> render_submit()

    assert has_element?(view, "#profile h1", "Ann")
    assert Profiles.get_user!(user.id).years_experience == 7
  end

  describe "goal and gap" do
    test "setting a goal shows the gap with graph prerequisites", %{conn: conn, user: user} do
      with_skills(user, %{@javascript => 4})
      {:ok, view, _html} = live(conn, ~p"/users/#{user}")

      view |> element("#set-goal") |> render_click()

      view
      |> form("#goal-form", goal: %{kind: "project", title: "Ship a Next.js app"})
      |> render_submit()

      assert has_element?(view, "#goal-title", "Ship a Next.js app")
      assert has_element?(view, "#gap-#{@next}", "Next.js")
      assert has_element?(view, "#gap-#{@node}", "Prerequisite")
      refute has_element?(view, "#gap-#{@javascript}")
    end

    test "removing and restoring a skill in the gap", %{conn: conn, user: user} do
      {:ok, _} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
      {:ok, view, _html} = live(conn, ~p"/users/#{user}")

      view |> element("#exclude-#{@node}") |> render_click()
      refute has_element?(view, "#gap-#{@node}")
      assert has_element?(view, "#restore-#{@node}")

      view |> element("#restore-#{@node}") |> render_click()
      assert has_element?(view, "#gap-#{@node}")
    end

    test "adding a skill to the goal", %{conn: conn, user: user} do
      {:ok, _} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
      {:ok, view, _html} = live(conn, ~p"/users/#{user}")

      view
      |> form("#add-goal-skill-form", goal_skill: %{skill_id: @docker, target_level: 3})
      |> render_submit()

      assert has_element?(view, "#gap-#{@docker}", "Added by you")
    end

    test "adding a skill to the profile updates the gap", %{conn: conn, user: user} do
      {:ok, _} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
      {:ok, view, _html} = live(conn, ~p"/users/#{user}")
      assert has_element?(view, "#gap-#{@javascript}")

      view
      |> form("#add-skill-form", user_skill: %{skill_id: @javascript, level: 4, years: 3})
      |> render_submit()

      refute has_element?(view, "#gap-#{@javascript}")
    end
  end

  describe "learning path" do
    test "orders steps with prerequisites first and marks where to start", %{
      conn: conn,
      user: user
    } do
      {:ok, _} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
      {:ok, view, _html} = live(conn, ~p"/users/#{user}")

      assert has_element?(view, "#step-#{@javascript}", "Next up")
      assert has_element?(view, "#step-#{@javascript}", "Unlocks Node.js, Next.js")
      assert has_element?(view, "#step-#{@next}")
    end

    test "the path follows profile changes", %{conn: conn, user: user} do
      {:ok, _} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
      {:ok, view, _html} = live(conn, ~p"/users/#{user}")

      view
      |> form("#add-skill-form", user_skill: %{skill_id: @javascript, level: 4, years: 3})
      |> render_submit()

      refute has_element?(view, "#step-#{@javascript}")
      assert has_element?(view, "#done-#{@javascript}")
      assert has_element?(view, "#step-#{@node}", "Next up")
    end
  end

  describe "progress" do
    setup %{user: user} do
      {:ok, _} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
      :ok
    end

    test "marking a step as done moves to the next one", %{conn: conn} = ctx do
      {:ok, view, _html} = live(conn, ~p"/users/#{ctx.user}")
      assert has_element?(view, "#next-step", "JavaScript")

      view |> element("#complete-#{@javascript}") |> render_click()

      assert has_element?(view, "#done-#{@javascript}")
      assert has_element?(view, "#next-step", "Node.js")
      assert has_element?(view, "#progress-summary", "1 of 3 steps done")
      assert has_element?(view, "#flash-info", "Next up: Node.js")
      assert Profiles.skill_levels(ctx.user)[@javascript] == 2
    end

    test "changing the goal records a revision and keeps done steps", %{conn: conn} = ctx do
      {:ok, view, _html} = live(conn, ~p"/users/#{ctx.user}")
      assert has_element?(view, "#revision-1", "Path created")

      view |> element("#complete-#{@javascript}") |> render_click()
      view |> element("#edit-goal") |> render_click()

      view
      |> form("#goal-form", goal: %{kind: "stack", title: "Learn React.js"})
      |> render_submit()

      assert has_element?(view, "#revision-3", "Goal changed")
      assert has_element?(view, "#revision-3", "Kept as done: JavaScript")
      assert has_element?(view, "#revision-3", "Removed: Node.js, Next.js")
      assert has_element?(view, "#done-#{@javascript}")
    end
  end

  test "a goal that names no known skill is not shown as reached", %{conn: conn} = ctx do
    {:ok, _goal} = Goals.set_goal(ctx.user, %{kind: :role, title: "Something new"})
    {:ok, view, _html} = live(conn, ~p"/users/#{ctx.user}")

    assert has_element?(view, "#journey-no-skills")
    refute has_element?(view, "#progress")
    refute render(view) =~ "Goal reached"

    {:ok, view, _html} = live(conn, ~p"/users/#{ctx.user}?tab=goal")
    assert has_element?(view, "#gap-empty", "No skills found")
  end

  test "the goal form suggests titles for the chosen kind", %{conn: conn} = ctx do
    {:ok, view, _html} = live(conn, ~p"/users/#{ctx.user}")
    view |> element("#set-goal") |> render_click()

    view |> form("#goal-form", goal: %{kind: "role"}) |> render_change()
    assert has_element?(view, "#goal-titles option[value='DevOps engineer']")
    refute has_element?(view, "#goal-titles option[value='Golang']")

    view |> form("#goal-form", goal: %{kind: "stack"}) |> render_change()
    assert has_element?(view, "#goal-titles option[value='Golang']")
    assert has_element?(view, "#goal_title[placeholder*='stack']")

    view |> element("#goal-ideas button", "Kubernetes") |> render_click()
    assert has_element?(view, "#goal_title[value='Kubernetes']")
    assert has_element?(view, "#goal_kind option[value='stack'][selected]")
  end

  describe "agent feature" do
    @react 9

    defp agent_answers(answer) do
      Application.put_env(:skillpath, Skillpath.LLM.Fake, respond: fn _request -> answer end)
      on_exit(fn -> Application.delete_env(:skillpath, Skillpath.LLM.Fake) end)
    end

    defp save_goal(view, title) do
      view |> element("#set-goal") |> render_click()
      view |> form("#goal-form", goal: %{kind: "project", title: title}) |> render_submit()
      render_async(view)
    end

    test "applies the agent's skills and says they came from the AI", %{conn: conn, user: user} do
      agent_answers(
        {:ok,
         %{
           "skills" => [
             %{"skill_id" => @react, "target_level" => 3, "reason" => "Next.js builds on React"},
             %{"skill_id" => 99_999, "target_level" => 3, "reason" => "Invented"}
           ]
         }}
      )

      {:ok, view, _html} = live(conn, ~p"/users/#{user}")
      save_goal(view, "Ship a Next.js app")

      assert has_element?(view, "#agent-skills[data-source=agent]", "AI suggestion")
      assert has_element?(view, "#gap-#{@react}", "Next.js builds on React")
      assert has_element?(view, "#gap-#{@next}")
      assert has_element?(view, "#revisions", "AI suggestions applied")
      assert has_element?(view, "#flash-info", "The AI added 1 skill to your goal: React.js")
    end

    test "falls back to the graph result and offers a retry", %{conn: conn, user: user} do
      agent_answers({:error, :timeout})

      {:ok, view, _html} = live(conn, ~p"/users/#{user}")
      save_goal(view, "Ship a Next.js app")

      assert has_element?(view, "#agent-skills[data-source=fallback]", "AI unavailable")
      assert has_element?(view, "#agent-skills-reason", "timed out")
      assert has_element?(view, "#flash-info", "The AI could not answer")
      assert has_element?(view, "#gap-#{@next}")

      agent_answers({:ok, %{"skills" => [%{"skill_id" => @react, "target_level" => 3}]}})
      view |> element("#ask-agent") |> render_click()
      render_async(view)

      assert has_element?(view, "#agent-skills[data-source=agent]")
      assert has_element?(view, "#gap-#{@react}")
    end

    test "without an API key the page still works on the graph", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/users/#{user}")
      save_goal(view, "Ship a Next.js app")

      assert has_element?(view, "#agent-skills-reason", "No API key")
      assert has_element?(view, "#step-#{@javascript}")
    end

    test "coaches a step, falling back to graph guidance", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/users/#{user}")
      save_goal(view, "Ship a Next.js app")

      view |> element("#coach-#{@javascript}") |> render_click()
      render_async(view)

      assert has_element?(view, "#guidance-#{@javascript}[data-source=fallback]", "JavaScript")

      agent_answers({:ok, @lesson})

      view |> element("#coach-#{@javascript}") |> render_click()
      render_async(view)

      assert has_element?(view, "#guidance-#{@javascript}[data-source=agent]", "AI guidance")
      assert has_element?(view, "#guidance-#{@javascript}", "Write ten small functions")
      assert has_element?(view, "#guidance-#{@javascript} pre code", "const add")

      view |> element("#close-guidance-#{@javascript}") |> render_click()
      refute has_element?(view, "#guidance-#{@javascript}")
    end

    test "keeps the agent's lesson, reopens it without a call and writes a new one on request",
         %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/users/#{user}")
      save_goal(view, "Ship a Next.js app")

      agent_answers({:ok, @lesson})
      view |> element("#coach-#{@javascript}") |> render_click()
      render_async(view)
      assert has_element?(view, "#lesson-saved-#{@javascript}")

      # From here the agent fails: a saved lesson must not need it.
      agent_answers({:error, :unavailable})
      {:ok, view, _html} = live(conn, ~p"/users/#{user}")
      assert has_element?(view, "#coach-#{@javascript}", "Open lesson")

      view |> element("#coach-#{@javascript}") |> render_click()
      assert has_element?(view, "#guidance-#{@javascript}[data-source=agent]")
      assert has_element?(view, "#guidance-#{@javascript}", "Write ten small functions")

      view |> element("#new-lesson-#{@javascript}") |> render_click()
      render_async(view)
      assert has_element?(view, "#guidance-#{@javascript}[data-source=fallback]")

      # The failed attempt leaves the saved lesson in place.
      view |> element("#close-guidance-#{@javascript}") |> render_click()
      assert has_element?(view, "#coach-#{@javascript}", "Open lesson")
    end
  end
end
