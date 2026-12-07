# Demo data: fictional people with profiles, goals and some progress.
#
#     mix run priv/repo/seeds.exs
#
# Does nothing when the database already has users.

case Skillpath.Demo.seed!() do
  {:ok, count} -> IO.puts("Created #{count} demo people.")
  :skipped -> IO.puts("Users already exist; demo data skipped.")
end
