defmodule Skillpath.DemoTest do
  use Skillpath.DataCase, async: false

  alias Skillpath.{Demo, Goals, Paths, Profiles}

  test "creates every demo person with a goal and the planned progress" do
    assert {:ok, 4} = Demo.seed!()

    users = Profiles.list_users()
    assert length(users) == 4

    for person <- Demo.people() do
      user = Enum.find(users, &(&1.name == person.user.name))
      # Finished steps add skills to the profile.
      assert length(user.skills) >= map_size(person.skills)

      path = user |> Goals.get_goal() |> Paths.get_path()
      assert path.open != [], "#{user.name} should have steps left"
      assert path.progress.done == person.done_steps
    end
  end

  test "does nothing when there are users already" do
    {:ok, _} = Demo.seed!()
    assert :skipped = Demo.seed!()
    assert length(Profiles.list_users()) == 4
  end
end
