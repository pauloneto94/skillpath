defmodule Skillpath.ProfilesFixtures do
  @moduledoc "Test helpers for creating users and their skills."

  alias Skillpath.Profiles

  def user_fixture(attrs \\ %{}) do
    {:ok, user} =
      attrs
      |> Enum.into(%{name: "Ada Example", headline: "Backend developer", years_experience: 6})
      |> Profiles.create_user()

    user
  end

  @doc "Adds `%{skill_id => level}` to the user and returns the reloaded user."
  def with_skills(user, levels) do
    for {skill_id, level} <- levels do
      {:ok, _} = Profiles.put_skill(user, %{skill_id: skill_id, level: level, years: level})
    end

    Profiles.get_user!(user.id)
  end
end
