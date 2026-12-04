defmodule Admin.Core.Memberships do
  @moduledoc """
  Item Memberships, over core's `item_membership` table (ADR 0003).
  """
  use Ash.Domain, otp_app: :admin

  resources do
    resource Admin.Core.Memberships.ItemMembership
  end
end
