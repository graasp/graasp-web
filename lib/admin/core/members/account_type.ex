defmodule Admin.Core.Members.AccountType do
  @moduledoc "core's `account_type_enum`: a member (`individual`) or a guest."
  use Ash.Type.Enum, values: [:individual, :guest]

  def storage_type, do: :account_type_enum
end
