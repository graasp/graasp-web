defmodule Admin.CoreFixtures do
  @moduledoc """
  Rows in core's tables, written with plain SQL as core writes them, for tests of
  the Ash resources in `Admin.Core`.
  """
  alias Admin.Items.PathUtils
  alias Admin.Repo

  @doc "Inserts an individual account and returns its id."
  def account_row(attrs \\ %{}) do
    id = Ecto.UUID.generate()
    n = System.unique_integer([:positive])

    Repo.query!(
      "INSERT INTO account (id, name, email, type, is_validated) VALUES ($1, $2, $3, $4::text::account_type_enum, $5)",
      [
        Ecto.UUID.dump!(id),
        Map.get(attrs, :name, "account #{n}"),
        "account#{n}@example.com",
        Map.get(attrs, :type, "individual"),
        Map.get(attrs, :is_validated, true)
      ]
    )

    id
  end

  @doc """
  Inserts an item below `parent` (an item returned by this function, or nil for
  a root) and returns `%{id: id, path: path}`.
  """
  def item_row(parent \\ nil, attrs \\ %{}) do
    id = Ecto.UUID.generate()
    label = PathUtils.from_uuids([id])
    path = if parent, do: "#{parent.path}.#{label}", else: label

    Repo.query!(
      "INSERT INTO item (id, name, type, path, deleted_at) VALUES ($1, $2, 'folder', $3::text::ltree, $4)",
      [Ecto.UUID.dump!(id), Map.get(attrs, :name, "item"), path, Map.get(attrs, :deleted_at)]
    )

    %{id: id, path: path}
  end

  @doc ~s(Grants `permission` ("read", "write" or "admin") on `item` to the account.)
  def membership_row(account_id, item, permission) do
    Repo.query!(
      "INSERT INTO item_membership (account_id, item_path, permission) VALUES ($1, $2::text::ltree, $3::text::permission_enum)",
      [Ecto.UUID.dump!(account_id), item.path, permission]
    )

    :ok
  end

  @doc ~s(Sets a visibility ("public" or "hidden") on `item`.)
  def visibility_row(item, type) do
    Repo.query!(
      "INSERT INTO item_visibility (item_path, type) VALUES ($1::text::ltree, $2::text::item_visibility_type)",
      [item.path, type]
    )

    :ok
  end
end
