defmodule Skillpath.Profiles.User do
  @moduledoc """
  A person building a learning path. There is no authentication: the
  app is a single-machine demo and users are picked from a list.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}
  import Ecto.Changeset

  alias Skillpath.Profiles.UserSkill

  schema "users" do
    field :name, :string
    field :headline, :string
    field :years_experience, :integer, default: 0

    has_many :skills, UserSkill, preload_order: [desc: :level]

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(user, attrs) do
    user
    |> cast(attrs, [:name, :headline, :years_experience])
    |> update_change(:name, &String.trim/1)
    |> validate_required([:name])
    |> validate_length(:name, max: 80)
    |> validate_length(:headline, max: 160)
    |> validate_number(:years_experience, greater_than_or_equal_to: 0, less_than: 60)
  end
end
