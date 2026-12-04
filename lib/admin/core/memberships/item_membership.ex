defmodule Admin.Core.Memberships.ItemMembership do
  @moduledoc """
  core's `item_membership` table: an Item Membership grants a permission on an
  item and everything below it.

  `migrate? false` (ADR 0003, transition step 2). No policies yet: only the item
  policies read it, through `Admin.Core.Items.Item`'s relationships.
  """
  use Ash.Resource,
    domain: Admin.Core.Memberships,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "item_membership"
    repo Admin.Repo
    migrate? false

    identity_index_names one_per_item_and_account: "item_membership-item-member"

    references do
      reference :account, name: "item_membership_account_id_account_id_fk", on_delete: :delete
      reference :creator, name: "item_membership_creator_id_account_id_fk", on_delete: :nilify

      reference :item,
        name: "item_membership_item_path_item_path_fk",
        on_delete: :delete,
        on_update: :update
    end

    custom_indexes do
      index [:permission], name: "IDX_5ac5bdde333fca6bbeaf177ef9"
      index [:item_path], name: "IDX_d935785e7ecc015ed3ca048ff0"
      index [:item_path], name: "IDX_gist_item_membership_path", using: "gist"
      index [:account_id], name: "IDX_item_membership_account_id"
      index [:account_id, :permission], name: "IDX_item_membership_account_id_permission"
      index [:creator_id], name: "IDX_item_membership_creator_id"
      # added by admin (ADR 0003), needs btree_gist
      index [:account_id, :item_path],
        name: "IDX_gist_item_membership_account_id_item_path",
        using: "gist"
    end
  end

  actions do
    defaults [:read]
  end

  attributes do
    uuid_primary_key :id, public?: true

    attribute :permission, Admin.Core.Memberships.Permission,
      allow_nil?: false,
      public?: true

    create_timestamp :created_at, type: AshPostgres.TimestamptzUsec, public?: true
    update_timestamp :updated_at, type: AshPostgres.TimestamptzUsec, public?: true
  end

  relationships do
    belongs_to :item, Admin.Core.Items.Item,
      source_attribute: :item_path,
      destination_attribute: :path,
      attribute_type: AshPostgres.Ltree,
      allow_nil?: false,
      public?: true

    belongs_to :account, Admin.Core.Members.Account, allow_nil?: false, public?: true
    belongs_to :creator, Admin.Core.Members.Account, public?: true
  end

  identities do
    identity :one_per_item_and_account, [:item_path, :account_id]
  end
end
