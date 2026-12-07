defmodule Skillpath.Repo do
  use Ecto.Repo,
    otp_app: :skillpath,
    adapter: Ecto.Adapters.SQLite3
end
