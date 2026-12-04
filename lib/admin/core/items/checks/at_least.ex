defmodule Admin.Core.Items.Checks.AtLeast do
  @moduledoc """
  Policy check on `Admin.Core.Items.Item`: the actor's Effective Permission on
  the item is at least `permission`.

      authorize_if {Admin.Core.Items.Checks.AtLeast, permission: :write}

  A filter check, so a read keeps only the items that pass it. Without an actor
  it never passes.
  """
  use Ash.Policy.FilterCheck

  alias Admin.Core.Memberships.Permission

  @impl true
  def describe(opts), do: "actor has at least #{Keyword.fetch!(opts, :permission)} on the item"

  @impl true
  def filter(_actor, _context, opts) do
    permissions = opts |> Keyword.fetch!(:permission) |> Permission.at_least()

    expr(effective_permission(account_id: ^actor(:id)) in ^permissions)
  end
end
