defmodule Admin.Repo.Migrations.AddItemMembershipAccountIdItemPathIndex do
  @moduledoc """
  Composite `(account_id, item_path)` gist index on `item_membership` (ADR 0003,
  schema alignment): it halves the permission lookup behind the home list.
  Needs `btree_gist`, installed by the previous migration.

  Built concurrently so core's writes to `item_membership` aren't blocked, which
  can't run inside a transaction.
  """
  use Ecto.Migration

  @disable_ddl_transaction true
  @disable_migration_lock true

  def change do
    create_if_not_exists index(:item_membership, [:account_id, :item_path],
                           name: "IDX_gist_item_membership_account_id_item_path",
                           using: "gist",
                           concurrently: true
                         )
  end
end
