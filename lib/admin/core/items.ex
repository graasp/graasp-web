defmodule Admin.Core.Items do
  @moduledoc """
  Items and their visibilities, over core's tables (ADR 0003).
  """
  use Ash.Domain, otp_app: :admin

  resources do
    resource Admin.Core.Items.Item do
      # 403 for an existing item the actor can't read, 404 for a missing one, as in core
      define :get_item, action: :read, get_by: [:id], default_options: [authorize_with: :error]
    end

    resource Admin.Core.Items.ItemVisibility
  end
end
