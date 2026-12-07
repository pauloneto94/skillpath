defmodule SkillpathWeb.UserIndexLiveTest do
  use SkillpathWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Skillpath.ProfilesFixtures

  test "lists existing profiles", %{conn: conn} do
    user = user_fixture(%{name: "Ann"})
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#users a[href='/users/#{user.id}']", "Ann")
  end

  test "creates a profile and opens it", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert {:error, {:live_redirect, %{to: "/users/" <> _}}} =
             view
             |> form("#new-user-form", user: %{name: "Bea", years_experience: 2})
             |> render_submit()
  end

  test "shows validation errors", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    view |> form("#new-user-form", user: %{name: ""}) |> render_submit()
    assert has_element?(view, "#new-user-form p", "can't be blank")
  end
end
