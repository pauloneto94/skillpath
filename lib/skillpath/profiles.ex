defmodule Skillpath.Profiles do
  @moduledoc """
  Users and the skills they already have.
  """

  import Ecto.Query

  alias Skillpath.Profiles.{User, UserSkill}
  alias Skillpath.Repo

  ## Users

  @spec list_users() :: [User.t()]
  def list_users do
    User
    |> order_by(:name)
    |> Repo.all()
    |> Repo.preload(:skills)
  end

  @doc "Fetches a user with their skills preloaded, strongest first."
  @spec get_user!(integer() | String.t()) :: User.t()
  def get_user!(id), do: User |> Repo.get!(id) |> Repo.preload(:skills)

  @spec create_user(map()) :: {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def create_user(attrs) do
    %User{}
    |> User.changeset(attrs)
    |> Repo.insert()
    |> preload_skills()
  end

  @spec update_user(User.t(), map()) :: {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def update_user(%User{} = user, attrs) do
    user
    |> User.changeset(attrs)
    |> Repo.update()
    |> preload_skills()
  end

  @spec change_user(User.t(), map()) :: Ecto.Changeset.t()
  def change_user(%User{} = user, attrs \\ %{}), do: User.changeset(user, attrs)

  ## Skills

  @spec change_user_skill(UserSkill.t(), map()) :: Ecto.Changeset.t()
  def change_user_skill(%UserSkill{} = user_skill, attrs \\ %{}) do
    UserSkill.changeset(user_skill, attrs)
  end

  @doc """
  Adds a skill to the user's profile, or updates its level and years if
  the user already has it.
  """
  @spec put_skill(User.t(), map()) :: {:ok, UserSkill.t()} | {:error, Ecto.Changeset.t()}
  def put_skill(%User{id: user_id}, attrs) do
    %UserSkill{user_id: user_id}
    |> UserSkill.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:level, :years, :updated_at]},
      conflict_target: [:user_id, :skill_id],
      returning: true
    )
  end

  @doc """
  Raises a skill to at least `level`, keeping its years. Adds the skill
  if the user does not have it. Never lowers a level.
  """
  @spec raise_level(User.t(), integer(), pos_integer()) ::
          {:ok, UserSkill.t()} | {:error, Ecto.Changeset.t()}
  def raise_level(%User{id: user_id} = user, skill_id, level) do
    case Repo.get_by(UserSkill, user_id: user_id, skill_id: skill_id) do
      %UserSkill{level: current} = user_skill when current >= level ->
        {:ok, user_skill}

      existing ->
        years = if existing, do: existing.years, else: 0
        put_skill(user, %{skill_id: skill_id, level: level, years: years})
    end
  end

  @spec remove_skill(User.t(), integer()) :: :ok
  def remove_skill(%User{id: user_id}, skill_id) do
    UserSkill
    |> where(user_id: ^user_id, skill_id: ^skill_id)
    |> Repo.delete_all()

    :ok
  end

  @doc "The user's skills as `%{skill_id => level}`, the shape the planner works with."
  @spec skill_levels(User.t()) :: %{integer() => pos_integer()}
  def skill_levels(%User{id: user_id}) do
    UserSkill
    |> where(user_id: ^user_id)
    |> select([s], {s.skill_id, s.level})
    |> Repo.all()
    |> Map.new()
  end

  defp preload_skills({:ok, user}), do: {:ok, Repo.preload(user, :skills, force: true)}
  defp preload_skills(error), do: error
end
