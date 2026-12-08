defmodule SkillpathWeb.GuardLiveTest do
  # Not async: it routes the page's agent calls through the app's guard.
  use SkillpathWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Skillpath.ProfilesFixtures

  alias Skillpath.{Goals, Paths}
  alias Skillpath.LLM.Guard

  @javascript 7

  setup do
    Application.put_env(:skillpath, :llm_guard, Guard)

    on_exit(fn ->
      Application.put_env(:skillpath, :llm_guard, nil)
      Guard.set_fault(Guard, nil)
      Guard.reset(Guard)
    end)

    :ok = Guard.reset(Guard)
    user = user_fixture(%{name: "Ann"})
    {:ok, goal} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
    {:ok, _} = Paths.sync(user, goal, :goal_changed)
    %{user: user}
  end

  test "the dock opens on the breaker's state", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/users/#{user}")

    assert has_element?(view, "#guard-dock[data-state=closed]")
    refute has_element?(view, "#guard-panel")

    view |> element("#guard-toggle") |> render_click()
    assert has_element?(view, "#guard-track [data-active=true]", "Closed")
  end

  test "injected faults open the breaker, and the page falls back", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/users/#{user}")
    view |> element("#guard-toggle") |> render_click()
    view |> element("#fault-unavailable") |> render_click()
    assert has_element?(view, "#guard-fault-badge", "HTTP 5xx")

    for _ <- 1..3 do
      view |> element("#prove-#{@javascript}") |> render_click()
      render_async(view)
      view |> element("button[phx-click=cancel_check]") |> render_click()
    end

    # Each call reports to the guard, which tells the page.
    _ = :sys.get_state(Guard)
    render(view)
    assert has_element?(view, "#guard-dock[data-state=open]")
    assert has_element?(view, "#guard-events [data-result=fallback]")

    view |> element("#prove-#{@javascript}") |> render_click()
    render_async(view)
    assert has_element?(view, "#check-#{@javascript} [data-source=fallback]", "circuit breaker")
    _ = :sys.get_state(Guard)
    assert has_element?(view, "#guard-events [data-result=skipped]")

    view |> element("#guard-reset") |> render_click()
    assert has_element?(view, "#guard-dock[data-state=closed]")
  end
end
