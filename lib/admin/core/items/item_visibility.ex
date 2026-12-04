defmodule Admin.Core.Items.ItemVisibility do
  @moduledoc """
  core's `item_visibility` table: a public or hidden visibility set on an item,
  which applies to everything below it too.

  `migrate? false` (ADR 0003, transition step 2). No policies yet: only the item
  policies read it, through `Admin.Core.Items.Item`'s relationships.
  """
  use Ash.Resource,
    domain: Admin.Core.Items,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "item_visibility"
    repo Admin.Repo
    migrate? false

    identity_index_names one_per_item_and_type: "UQ_item_visibility_item_type"

    references do
      reference :creator, name: "FK_item_visibility_creator", on_delete: :nilify

      reference :item,
        name: "FK_item_visibility_item",
        on_delete: :delete,
        on_update: :update
    end

    custom_indexes do
      index [:item_path], name: "IDX_gist_item_visibility_path", using: "gist"
    end
  end

  actions do
    defaults [:read]
  end

  attributes do
    uuid_primary_key :id, public?: true
    attribute :type, Admin.Core.Items.VisibilityType, allow_nil?: false, public?: true
    create_timestamp :created_at, type: AshPostgres.TimestamptzUsec, public?: true
  end

  relationships do
    belongs_to :item, Admin.Core.Items.Item,
      source_attribute: :item_path,
      destination_attribute: :path,
      attribute_type: AshPostgres.Ltree,
      allow_nil?: false,
      public?: true

    belongs_to :creator, Admin.Core.Members.Account, public?: true
  end

  identities do
    identity :one_per_item_and_type, [:item_path, :type]
  end
end
