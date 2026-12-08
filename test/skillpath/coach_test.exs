defmodule Skillpath.CoachTest do
  # Not async: one test sets the global LLM_SIMULATE_FAILURE config.
  use ExUnit.Case, async: false

  alias Skillpath.Coach
  alias Skillpath.Coach.Guidance
  alias Skillpath.Coach.Guidance.Concept
  alias Skillpath.Goals.Suggestions
  alias Skillpath.LLM.Fake

  # Skill ids from priv/skills.json
  @javascript 7
  @react 9
  @docker 13
  @node 33
  @next 113

  @goal %{kind: :project, title: "Ship a Next.js app", description: "Deployed with Docker"}

  defp answering(answer), do: [llm: [adapter: Fake, respond: fn _request -> answer end]]

  describe "suggest_skills/2" do
    test "uses the agent's skills and keeps graph suggestions it did not mention" do
      answer =
        {:ok,
         %{
           "skills" => [
             %{
               "skill_id" => @react,
               "target_level" => 3,
               "reason" => "Next.js is built on React"
             },
             %{"skill_id" => @next, "target_level" => 4, "reason" => "The core of the project"}
           ]
         }}

      assert {:ok, suggestions, :agent} = Coach.suggest_skills(@goal, answering(answer))

      by_id = Map.new(suggestions, &{&1.skill_id, &1})

      assert %{source: :agent, target_level: 3, reason: "Next.js is built on React"} =
               by_id[@react]

      assert %{source: :agent, target_level: 4} = by_id[@next]
      # Named in the text, not by the agent: kept from the graph.
      assert %{source: :text} = by_id[@docker]
    end

    test "drops invented skill ids and impossible levels" do
      answer =
        {:ok,
         %{
           "skills" => [
             %{"skill_id" => 99_999, "target_level" => 3, "reason" => "Invented"},
             %{"skill_id" => @node, "target_level" => 9, "reason" => "Level out of range"},
             %{"skill_id" => "7", "target_level" => 3, "reason" => "Id as a string"},
             %{"skill_id" => @javascript, "target_level" => 3, "reason" => "Valid"}
           ]
         }}

      assert {:ok, suggestions, :agent} = Coach.suggest_skills(@goal, answering(answer))

      agent_ids = for %{source: :agent, skill_id: id} <- suggestions, do: id
      assert agent_ids == [@javascript]
    end

    test "falls back to the graph when no suggested skill is in the graph" do
      answer = {:ok, %{"skills" => [%{"skill_id" => 99_999, "target_level" => 3}]}}

      assert {:ok, suggestions, {:fallback, :no_valid_skills}} =
               Coach.suggest_skills(@goal, answering(answer))

      assert suggestions == Suggestions.from_graph(@goal)
    end

    test "falls back to the graph when the answer has the wrong shape" do
      assert {:ok, _, {:fallback, :invalid_shape}} =
               Coach.suggest_skills(@goal, answering({:ok, %{"skils" => []}}))

      assert {:ok, _, {:fallback, :invalid_shape}} =
               Coach.suggest_skills(@goal, answering({:ok, %{"skills" => "Next.js"}}))
    end

    test "falls back to the graph with the reason the call failed" do
      for reason <- [:not_configured, :timeout, :unavailable, :rate_limited, :invalid_json] do
        assert {:ok, suggestions, {:fallback, ^reason}} =
                 Coach.suggest_skills(@goal, answering({:error, reason}))

        assert suggestions == Suggestions.from_graph(@goal)
      end
    end

    @tag :capture_log
    test "falls back when the adapter raises" do
      opts = [llm: [adapter: Fake, respond: fn _request -> raise "boom" end]]
      assert {:ok, _, {:fallback, :crashed}} = Coach.suggest_skills(@goal, opts)
    end

    test "LLM_SIMULATE_FAILURE forces the fallback even when the agent would answer" do
      Application.put_env(:skillpath, :llm_simulate_failure, "timeout")
      on_exit(fn -> Application.delete_env(:skillpath, :llm_simulate_failure) end)

      answer = {:ok, %{"skills" => [%{"skill_id" => @react, "target_level" => 3}]}}

      assert {:ok, _, {:fallback, :timeout}} = Coach.suggest_skills(@goal, answering(answer))
    end

    test "only offers the agent ids from the graph" do
      respond = fn request ->
        ids = request.schema.properties.skills.items.properties.skill_id.enum
        send(self(), {:ids, ids})
        {:error, :timeout}
      end

      Coach.suggest_skills(@goal, llm: [adapter: Fake, respond: respond])

      assert_received {:ids, ids}
      assert @next in ids
      refute 99_999 in ids
    end
  end

  describe "guide_step/3" do
    @step %{
      skill_id: @next,
      from_level: 0,
      to_level: 2,
      transfer_from: [@react],
      unlocks: []
    }

    @lesson %{
      "summary" => "Next.js adds routing and rendering on top of React.",
      "bridge" => "Your React components work unchanged.",
      "concepts" => [
        %{
          "name" => "File-based routing",
          "explanation" => "Each file in app/ is a route.",
          "example" =>
            "// app/about/page.tsx\nexport default function Page() {\n  return <h1>About</h1>\n}\n",
          "example_is_code" => true
        },
        %{
          "name" => "Server components",
          "explanation" => "Components render on the server by default.",
          "example" => "A product page that reads prices from the database.",
          "example_is_code" => false
        },
        %{"name" => " ", "explanation" => "dropped: no name"}
      ],
      "walkthrough" => ["Create the app", "Add a page"],
      "pitfalls" => ["Using browser APIs in a server component"],
      "exercise" => "Build a two-page blog.",
      "actions" => ["Build a two-page app", "  ", "Add an API route"],
      "resources" => ["Next.js docs: Getting started"],
      "done_when" => "You can deploy a small app with server rendering."
    }

    test "returns the agent's lesson, dropping empty parts" do
      assert {:ok, %Guidance{} = lesson, :agent} =
               Coach.guide_step(@step, %{@react => 4}, answering({:ok, @lesson}))

      assert lesson.actions == ["Build a two-page app", "Add an API route"]
      assert [%Concept{code?: true} = routing, %Concept{code?: false}] = lesson.concepts
      assert routing.example =~ "export default function Page()"
      assert lesson.exercise == "Build a two-page blog."
    end

    test "rejects a lesson without enough key ideas or an exercise" do
      for broken <- [
            Map.put(@lesson, "concepts", Enum.take(@lesson["concepts"], 1)),
            Map.put(@lesson, "exercise", "")
          ] do
        assert {:ok, _graph_lesson, {:fallback, :invalid_shape}} =
                 Coach.guide_step(@step, %{}, answering({:ok, broken}))
      end
    end

    test "asks for more time and room than a short answer" do
      respond = fn request ->
        send(self(), {:request, request})
        {:error, :timeout}
      end

      Coach.guide_step(@step, %{}, llm: [adapter: Fake, respond: respond])

      assert_received {:request, %{timeout_ms: timeout, max_tokens: tokens}}
      assert timeout > 30_000 and tokens >= 4_000
    end

    test "passes what the person knows to the agent" do
      respond = fn request ->
        send(self(), {:prompt, request.prompt})
        {:error, :timeout}
      end

      Coach.guide_step(@step, %{@react => 4}, llm: [adapter: Fake, respond: respond])

      assert_received {:prompt, prompt}
      assert prompt =~ "React.js (Advanced)"
    end

    test "falls back to graph guidance when the answer is incomplete" do
      answer = {:ok, %{"summary" => "Learn it.", "actions" => [], "done_when" => ""}}

      assert {:ok, %Guidance{} = guidance, {:fallback, :invalid_shape}} =
               Coach.guide_step(@step, %{}, answering(answer))

      assert guidance.summary =~ "Next.js is new to you"
      assert guidance.bridge =~ "React.js"
      assert guidance.exercise =~ "Next.js"
    end

    test "falls back to graph guidance when the call fails" do
      assert {:ok, %Guidance{}, {:fallback, :not_configured}} =
               Coach.guide_step(@step, %{}, answering({:error, :not_configured}))
    end
  end
end
