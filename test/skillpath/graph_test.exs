defmodule Skillpath.GraphTest do
  use ExUnit.Case, async: true

  alias Skillpath.Graph
  alias Skillpath.Graph.Skill

  # JavaScript > Node.js > Next.js, JavaScript > React.js, Vue.js
  # Jira comes before its parent, as in the real file.
  @entries [
    %{"id" => 225, "name" => "Jira", "parent_id" => 60},
    %{"id" => 7, "name" => "JavaScript", "parent_id" => nil},
    %{"id" => 33, "name" => "Node.js", "parent_id" => 7},
    %{"id" => 113, "name" => "Next.js", "parent_id" => 33},
    %{"id" => 9, "name" => "React.js", "parent_id" => 7},
    %{"id" => 10, "name" => "Vue.js", "parent_id" => 7},
    %{"id" => 56, "name" => "Java", "parent_id" => nil},
    %{"id" => 60, "name" => "Project Management", "parent_id" => nil},
    %{"id" => 91, "name" => "C#", "parent_id" => 104},
    %{"id" => 104, "name" => ".NET", "parent_id" => nil},
    %{"id" => 90, "name" => "C++", "parent_id" => nil},
    %{"id" => 133, "name" => "Google Cloud", "parent_id" => 999}
  ]

  setup do
    %{graph: Graph.new(@entries)}
  end

  describe "new/1" do
    test "accepts a parent listed after its child", %{graph: graph} do
      assert Graph.get!(225, graph).parent_id == 60
      assert [%Skill{name: "Jira"}] = Graph.children(60, graph)
    end

    test "turns a skill with an unknown parent into a root", %{graph: graph} do
      assert Graph.get!(133, graph).parent_id == nil
    end
  end

  describe "ancestors/2" do
    test "lists ancestors nearest first", %{graph: graph} do
      assert Graph.ancestors(113, graph) |> Enum.map(& &1.name) == ["Node.js", "JavaScript"]
    end

    test "stops at a parent loop instead of recursing forever" do
      looped =
        Graph.new([
          %{"id" => 1, "name" => "A", "parent_id" => 2},
          %{"id" => 2, "name" => "B", "parent_id" => 1}
        ])

      assert [%{id: 2}] = Graph.ancestors(1, looped)
    end

    test "is empty for roots and unknown ids", %{graph: graph} do
      assert Graph.ancestors(7, graph) == []
      assert Graph.ancestors(123_456, graph) == []
    end
  end

  test "children/2 and siblings/2", %{graph: graph} do
    assert Graph.children(7, graph) |> Enum.map(& &1.name) == ["Node.js", "React.js", "Vue.js"]
    assert Graph.siblings(9, graph) |> Enum.map(& &1.name) == ["Node.js", "Vue.js"]
    assert Graph.siblings(7, graph) == []
  end

  test "depth/2", %{graph: graph} do
    assert Graph.depth(7, graph) == 0
    assert Graph.depth(113, graph) == 2
  end

  test "names/2 skips unknown ids", %{graph: graph} do
    assert Graph.names([7, 123_456, 9], graph) == ["JavaScript", "React.js"]
  end

  describe "search/2" do
    test "matches substrings, case-insensitive, exact match first", %{graph: graph} do
      assert Graph.search("java", graph) |> Enum.map(& &1.name) == ["Java", "JavaScript"]
    end

    test "returns nothing for a blank query", %{graph: graph} do
      assert Graph.search("  ", graph) == []
    end
  end

  describe "mentioned_in/2" do
    test "finds skills named as whole words", %{graph: graph} do
      text = "I want to build a Next.js front end and learn react.js, deployed on Google Cloud."

      assert Graph.mentioned_in(text, graph) |> Enum.map(& &1.name) |> Enum.sort() ==
               ["Google Cloud", "Next.js", "React.js"]
    end

    test "does not match a name inside a longer one", %{graph: graph} do
      assert Graph.mentioned_in("Senior JavaScript developer", graph) |> Enum.map(& &1.name) ==
               ["JavaScript"]
    end

    test "handles names with symbols", %{graph: graph} do
      names = Graph.mentioned_in("Moving from C++ to C# on .NET.", graph) |> Enum.map(& &1.name)
      assert Enum.sort(names) == Enum.sort([".NET", "C#", "C++"])
    end
  end

  describe "the real skills.json" do
    test "is loaded at startup and every parent exists" do
      graph = Graph.current()

      assert map_size(graph.skills) == 100
      assert Graph.get!(113, graph).name == "Next.js"
      assert Graph.ancestors(113, graph) |> Enum.map(& &1.id) == [33, 7]
    end
  end
end
