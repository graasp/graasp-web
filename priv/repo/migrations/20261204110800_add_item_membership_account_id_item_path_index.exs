defmodule Admin.Repo.Migrations.AddItemMembershipAccountIdItemPathIndex do
  @moduledoc """
  Composite `(account_id, item_path)` gist index on `item_membership` (ADR 0003,
  schema alignment): it halves the permission lookup behind the home list.
  Needs `btree_gist`, installed by the previous migration.

  Built concurrently so core's writes to `item_membership` aren't blocked, which
  can't run inside a transaction. A failed concurrent build leaves an invalid
  index behind under the same name, so a rerun drops it first.
  """
  use Ecto.Migration

  @disable_ddl_transaction true
  @disable_migration_lock true

  @index_name "IDX_gist_item_membership_account_id_item_path"

  def up do
    drop_if_exists index(:item_membership, [:account_id, :item_path],
                     name: @index_name,
                     concurrently: true
                   )

    create index(:item_membership, [:account_id, :item_path],
             name: @index_name,
             using: "gist",
             concurrently: true
           )
  end

  def down do
    drop_if_exists index(:item_membership, [:account_id, :item_path],
                     name: @index_name,
                     concurrently: true
                   )
  end
end
