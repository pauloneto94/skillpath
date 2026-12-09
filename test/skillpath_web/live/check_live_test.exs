defmodule SkillpathWeb.CheckLiveTest do
  # Not async: the fake LLM's answers live in the application env.
  use SkillpathWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Skillpath.ProfilesFixtures

  alias Skillpath.{Goals, Paths}

  # Skill ids from priv/skills.json
  @javascript 7
  @node 33

  @answer "I would build a small to-do list that adds and removes items in the browser, " <>
            "with event listeners, functions and arrays to hold the state."

  setup do
    user = user_fixture(%{name: "Ann"})
    {:ok, goal} = Goals.set_goal(user, %{kind: :project, title: "Ship a Next.js app"})
    {:ok, _} = Paths.sync(user, goal, :goal_changed)
    %{user: user}
  end

  # The fake model writes a question or grades, depending on the request.
  defp agent(grade) do
    respond = fn
      %{schema: %{properties: %{question: _}}} ->
        {:ok,
         %{
           "question" => "How would you keep a list in sync with the page?",
           "key_points" => ["state in an array", "re-render on change"],
           "hint" => "Think about where the data lives."
         }}

      %{schema: %{properties: %{score: _}}} ->
        grade

      _other ->
        {:error, :not_configured}
    end

    Application.put_env(:skillpath, Skillpath.LLM.Fake, respond: respond)
    on_exit(fn -> Application.delete_env(:skillpath, Skillpath.LLM.Fake) end)
  end

  defp prove(view, skill_id, answer) do
    view |> element("#prove-#{skill_id}") |> render_click()
    render_async(view)

    view
    |> form("#check-form-#{skill_id}", check: %{answer: answer})
    |> render_submit(%{skill_id: skill_id})

    render_async(view)
  end

  test "an AI-graded pass completes the step", %{conn: conn, user: user} do
    agent(
      {:ok,
       %{"score" => 86, "feedback" => "Clear and concrete.", "strengths" => [], "gaps" => []}}
    )

    {:ok, view, _html} = live(conn, ~p"/users/#{user}")

    view |> element("#prove-#{@javascript}") |> render_click()
    render_async(view)
    assert has_element?(view, "#check-question-#{@javascript}", "keep a list in sync")

    prove_answer(view, @javascript)

    # The grade opens inside the finished step's own card.
    assert has_element?(view, "#done-details-#{@javascript}[open] #proof [data-source=agent]")
    assert has_element?(view, "#proven-#{@javascript}", "Proven 86")

    # Once closed, the stored check can still be opened from the card.
    view |> element("#proof button[phx-click=dismiss_proof]") |> render_click()
    refute has_element?(view, "#proof")
    assert has_element?(view, "#stored-check-#{@javascript}", "Clear and concrete.")
    assert has_element?(view, "#step-#{@node}", "Next up")
    assert has_element?(view, "#revisions", "Step proven in a check")

    # The map moves on with the path.
    assert has_element?(view, ~s(#path-map-wide-#{@javascript}[data-station=done]))
    assert has_element?(view, ~s(#path-map-wide-#{@node}[data-station=active]))
  end

  test "the path map shows each step and the goal", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/users/#{user}")

    assert has_element?(
             view,
             ~s(#path-map-wide-#{@javascript}[data-station=active][href="#step-#{@javascript}"])
           )

    assert has_element?(view, ~s(#path-map-narrow-#{@node}[data-station=pending]))
    assert has_element?(view, "#path-map-wide [data-station=goal]", "Ship a Next.js app")
  end

  test "a low AI grade keeps the step open and offers a new question",
       %{conn: conn, user: user} do
    agent(
      {:ok, %{"score" => 20, "feedback" => "Too vague.", "strengths" => [], "gaps" => ["state"]}}
    )

    {:ok, view, _html} = live(conn, ~p"/users/#{user}")
    prove(view, @javascript, @answer)

    assert has_element?(view, "#check-#{@javascript}[data-outcome=failed]", "Too vague.")
    assert has_element?(view, "#retry-check-#{@javascript}")
    assert has_element?(view, "#step-#{@javascript}", "Next up")
  end

  test "without the AI, the graph asks and grades, and says so", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/users/#{user}")

    view |> element("#prove-#{@javascript}") |> render_click()
    render_async(view)
    assert has_element?(view, "#check-#{@javascript} [data-source=fallback]", "No API key")

    prove_answer(view, @javascript)

    assert has_element?(view, "[data-source=fallback]", "Graph grade")
  end

  test "a too-short answer is not sent for grading", %{conn: conn, user: user} do
    agent({:ok, %{"score" => 90, "feedback" => "x", "strengths" => [], "gaps" => []}})
    {:ok, view, _html} = live(conn, ~p"/users/#{user}")

    view |> element("#prove-#{@javascript}") |> render_click()
    render_async(view)

    view
    |> form("#check-form-#{@javascript}", check: %{answer: "idk"})
    |> render_submit(%{skill_id: @javascript})

    assert has_element?(view, "#check-#{@javascript}[data-state=asking]")
    assert has_element?(view, "#check-form-#{@javascript}", "Write a few sentences")
  end

  defp prove_answer(view, skill_id) do
    view
    |> form("#check-form-#{skill_id}", check: %{answer: @answer})
    |> render_submit(%{skill_id: skill_id})

    render_async(view)
  end
end
