defmodule Admin.Repo do
  # A thin wrapper around an Ecto.Repo (ADR 0003): Ecto code keeps using it as before.
  use AshPostgres.Repo, otp_app: :admin

  # Read by `mix ash_postgres.generate_migrations`, which installs the missing ones
  # in a migration. "ash-functions" is AshPostgres's SQL functions, needed among
  # others by `authorize_with: :error`; "btree_gist" backs the composite
  # `item_membership (account_id, item_path)` index.
  def installed_extensions do
    ["ltree", "uuid-ossp", "citext", "btree_gist", "ash-functions"]
  end

  def min_pg_version, do: %Version{major: 16, minor: 0, patch: 0}

  # core's timestamp columns are all `timestamptz`
  def use_timestamptz?, do: true
end
