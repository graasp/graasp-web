defmodule Admin.Core.Members do
  @moduledoc """
  Core's accounts, members and guests alike, over its `account` table (ADR 0003).
  """
  use Ash.Domain, otp_app: :admin

  resources do
    resource Admin.Core.Members.Account
  end
end
