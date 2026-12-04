defmodule Admin.Core.Memberships.Permission do
  @moduledoc """
  core's `permission_enum`, declared `read < write < admin` in Postgres, so
  `max` over it gives the highest permission.
  """
  use Ash.Type.Enum, values: [:read, :write, :admin]

  def storage_type, do: :permission_enum

  @doc """
  The permissions that are at least `permission`.

      iex> Admin.Core.Memberships.Permission.at_least(:write)
      [:write, :admin]
  """
  def at_least(permission) do
    Enum.drop_while(values(), &(&1 != permission))
  end
end
