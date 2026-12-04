defmodule Admin.Core.Items.Item do
  @moduledoc """
  core's `item` table, and the shared item policies (ADR 0003).

  - `effective_permission(account_id: id)`: the account's Effective Permission
    on the item, nil when it holds none.
  - `{Admin.Core.Items.Checks.AtLeast, permission: p}`: the actor's Effective
    Permission is at least `p`.
  - Reads: accounts with write or admin see the item, Hidden Items included.
    Readers and everyone on a public item see it unless it is a Hidden Item.
    Call reads with `authorize_with: :error` (`Admin.Core.Items.get_item/2`
    does) to get a 403 for an existing item and a 404 for a missing one.

  The primary read leaves out soft-deleted items, as core does.

  `migrate? false` (ADR 0003, transition step 2).
  """
  use Ash.Resource,
    domain: Admin.Core.Items,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    # the primary read leaves out soft-deleted items on purpose, as core does
    primary_read_warning?: false

  alias Admin.Core.Items.Checks.AtLeast
  alias Admin.Core.Items.ItemVisibility
  alias Admin.Core.Memberships.{ItemMembership, Permission}

  postgres do
    table "item"
    repo Admin.Repo
    migrate? false

    identity_index_names unique_path: "item_path_key1"

    references do
      reference :creator, name: "FK_bdc46717fadc2f04f3093e51fd5", on_delete: :nilify
    end

    custom_indexes do
      index [:creator_id], name: "IDX_bdc46717fadc2f04f3093e51fd"
      index [:path], name: "IDX_gist_item_path", using: "gist"

      index [:path],
        name: "IDX_gist_item_path_deleted_at",
        using: "gist",
        where: "deleted_at IS NULL"

      index [:deleted_at], name: "IDX_item_deleted_at"
    end
  end

  actions do
    read :read do
      primary? true
      filter expr(is_nil(deleted_at))
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if {AtLeast, permission: :write}
      forbid_if expr(is_hidden)
      authorize_if {AtLeast, permission: :read}
      authorize_if expr(is_public)
    end
  end

  attributes do
    # core generates item ids itself, there is no default in the table
    attribute :id, :uuid,
      primary_key?: true,
      allow_nil?: false,
      default: &Ash.UUID.generate/0,
      public?: true

    attribute :name, :string, allow_nil?: false, constraints: [max_length: 500], public?: true
    attribute :type, :string, allow_nil?: false, default: "folder", public?: true
    attribute :description, :string, constraints: [max_length: 5000], public?: true
    attribute :path, AshPostgres.Ltree, allow_nil?: false, public?: true
    attribute :lang, :string, allow_nil?: false, default: "en", public?: true
    attribute :order, :decimal, public?: true
    attribute :extra, :map, allow_nil?: false, default: %{}, public?: true
    attribute :settings, :map, allow_nil?: false, default: %{}, public?: true
    attribute :deleted_at, AshPostgres.TimestamptzUsec, public?: true

    create_timestamp :created_at, type: AshPostgres.TimestamptzUsec, public?: true
    update_timestamp :updated_at, type: AshPostgres.TimestamptzUsec, public?: true
  end

  relationships do
    belongs_to :creator, Admin.Core.Members.Account, public?: true

    # memberships granted on the item or one of its ancestors
    has_many :ancestor_memberships, ItemMembership do
      no_attributes? true
      filter expr(ancestor_or_self(item_path, parent(path)))
    end

    # visibilities set on the item or one of its ancestors
    has_many :ancestor_visibilities, ItemVisibility do
      no_attributes? true
      filter expr(ancestor_or_self(item_path, parent(path)))
    end
  end

  calculations do
    calculate :effective_permission,
              Permission,
              expr(
                max(ancestor_memberships,
                  field: :permission,
                  query: [filter: expr(account_id == ^arg(:account_id))]
                )
              ) do
      public? true
      argument :account_id, :uuid
    end
  end

  aggregates do
    # a Hidden Item
    exists :is_hidden, :ancestor_visibilities do
      filter expr(type == :hidden)
      public? true
    end

    exists :is_public, :ancestor_visibilities do
      filter expr(type == :public)
      public? true
    end
  end

  identities do
    identity :unique_path, [:path]
  end
end
