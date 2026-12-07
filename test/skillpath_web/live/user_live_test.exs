defmodule SkillpathWeb.UserLiveTest do
  use SkillpathWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Skillpath.ProfilesFixtures

  alias Skillpath.Profiles

  @php 1
  @laravel 4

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
end
