defmodule Admin.Core.Members.Account do
  @moduledoc """
  core's `account` table: members (`individual`) and guests.

  `migrate? false`: Ash doesn't generate migrations for the table until this
  resource describes it completely (ADR 0003, transition step 2). No policies yet: nothing reads it on
  an actor's behalf.
  """
  use Ash.Resource,
    domain: Admin.Core.Members,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "account"
    repo Admin.Repo
    migrate? false

    identity_index_names name_per_item_login_schema: "UQ_account_name_item_login_schema_id",
                         unique_email: "member_email_key1"

    custom_indexes do
      index [:type], name: "IDX_account_type"
    end

    check_constraints do
      check_constraint :email, "CHK_account_email",
        check: "email IS NOT NULL OR type::text <> 'individual'"

      check_constraint :enable_save_actions, "CHK_account_enable_save_actions",
        check: "enable_save_actions IS NOT NULL OR type::text <> 'individual'"

      check_constraint :extra, "CHK_account_extra",
        check: "extra IS NOT NULL OR type::text <> 'individual'"

      check_constraint :is_validated, "CHK_account_is_validated",
        check: "is_validated IS NOT NULL OR type::text <> 'individual'"
    end
  end

  actions do
    defaults [:read]
  end

  attributes do
    uuid_primary_key :id, public?: true

    attribute :name, :string,
      allow_nil?: false,
      constraints: [max_length: 100],
      public?: true

    attribute :email, :string, constraints: [max_length: 150], public?: true

    attribute :type, Admin.Core.Members.AccountType,
      allow_nil?: false,
      default: :individual,
      public?: true

    attribute :is_validated, :boolean, default: false, public?: true
    attribute :enable_save_actions, :boolean, default: true, public?: true
    attribute :extra, :map, allow_nil?: false, default: %{}, public?: true
    attribute :item_login_schema_id, :uuid, public?: true
    attribute :user_agreements_date, AshPostgres.TimestamptzUsec, public?: true
    attribute :last_authenticated_at, AshPostgres.TimestamptzUsec, public?: true
    attribute :marketing_emails_subscribed_at, AshPostgres.TimestamptzUsec, public?: true

    create_timestamp :created_at, type: AshPostgres.TimestamptzUsec, public?: true
    update_timestamp :updated_at, type: AshPostgres.TimestamptzUsec, public?: true
  end

  identities do
    identity :name_per_item_login_schema, [:name, :item_login_schema_id]
    identity :unique_email, [:email]
  end
end
