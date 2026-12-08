defmodule Skillpath.ProfilesTest do
  use Skillpath.DataCase, async: false

  import Skillpath.ProfilesFixtures

  alias Skillpath.Profiles

  # Skill ids from priv/skills.json
  @php 1
  @laravel 4
  @javascript 7

  describe "users" do
    test "create_user/1 trims the name and starts with no skills" do
      assert {:ok, user} = Profiles.create_user(%{name: "  Grace  ", years_experience: 3})
      assert user.name == "Grace"
      assert user.skills == []
    end

    test "create_user/1 requires a name" do
      assert {:error, changeset} = Profiles.create_user(%{name: " "})
      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end

    test "list_users/0 is sorted by name" do
      user_fixture(%{name: "Zoe"})
      user_fixture(%{name: "Ann"})
      assert Profiles.list_users() |> Enum.map(& &1.name) == ["Ann", "Zoe"]
    end

    test "update_user/2 changes experience" do
      assert {:ok, user} = Profiles.update_user(user_fixture(), %{years_experience: 9})
      assert user.years_experience == 9
    end
  end

  describe "skills" do
    setup do
      %{user: user_fixture()}
    end

    test "set_level/3 changes a level the user has, and only that", %{user: user} do
      {:ok, _} = Profiles.put_skill(user, %{skill_id: @php, level: 2, years: 3})

      assert {:ok, %{level: 4, years: 3}} = Profiles.set_level(user, @php, 4)
      assert {:error, :not_found} = Profiles.set_level(user, @laravel, 4)
      assert {:error, %Ecto.Changeset{}} = Profiles.set_level(user, @php, 9)
    end

    test "raise_level/3 keeps the higher level and the years, or adds the skill",
         %{user: user} do
      {:ok, _} = Profiles.put_skill(user, %{skill_id: @php, level: 4, years: 6})

      assert {:ok, %{level: 4, years: 6}} = Profiles.raise_level(user, @php, 2)
      assert {:ok, %{level: 5, years: 6}} = Profiles.raise_level(user, @php, 5)
      assert {:ok, %{level: 3, years: 0}} = Profiles.raise_level(user, @laravel, 3)
      assert Profiles.skill_levels(user) == %{@php => 5, @laravel => 3}
    end

    test "put_skill/2 adds a skill from the graph", %{user: user} do
      assert {:ok, _} = Profiles.put_skill(user, %{skill_id: @php, level: 5, years: 6})
      assert Profiles.skill_levels(user) == %{@php => 5}
    end

    test "put_skill/2 updates an existing skill instead of duplicating it", %{user: user} do
      {:ok, _} = Profiles.put_skill(user, %{skill_id: @php, level: 2, years: 1})
      {:ok, _} = Profiles.put_skill(user, %{skill_id: @php, level: 4, years: 3})

      assert [skill] = Profiles.get_user!(user.id).skills
      assert {skill.level, skill.years} == {4, 3}
    end

    test "put_skill/2 rejects ids outside the graph and invalid levels", %{user: user} do
      assert {:error, changeset} = Profiles.put_skill(user, %{skill_id: 424_242, level: 9})

      assert %{skill_id: ["is not in the skill graph"], level: ["is invalid"]} =
               errors_on(changeset)
    end

    test "remove_skill/2", %{user: user} do
      user = with_skills(user, %{@php => 5, @laravel => 4, @javascript => 2})
      assert :ok = Profiles.remove_skill(user, @laravel)
      assert Profiles.skill_levels(user) == %{@php => 5, @javascript => 2}
    end

    test "get_user!/1 preloads skills strongest first", %{user: user} do
      user = with_skills(user, %{@javascript => 2, @php => 5})
      assert Enum.map(user.skills, & &1.skill_id) == [@php, @javascript]
    end
  end
end
