defmodule SkillpathWeb.UserLiveTest do
  use SkillpathWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Skillpath.ProfilesFixtures

  alias Skillpath.{Goals, Profiles}

  @php 1
  @laravel 4
  @javascript 7
  @node 33
  @next 113
  @docker 13

  setup do
    %{user: user_fixture(%{name: "Ann"})}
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
end
