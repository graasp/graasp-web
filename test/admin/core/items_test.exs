defmodule Admin.Core.ItemsTest do
  use Admin.DataCase, async: true

  import Admin.CoreFixtures

  alias Admin.Core.Items
  alias Admin.Core.Items.Item
  alias Admin.Core.Members.Account

  defp effective_permission(item, account_id) do
    Item
    |> Ash.get!(item.id, authorize?: false)
    |> Ash.load!([effective_permission: %{account_id: account_id}], authorize?: false)
    |> Map.fetch!(:effective_permission)
  end

  describe "Effective Permission" do
    test "is inherited from a membership on an ancestor" do
      account = account_row()
      root = item_row()
      child = item_row(root)
      grandchild = item_row(child)
      membership_row(account, root, "read")

      assert effective_permission(grandchild, account) == :read
    end

    test "is the highest permission among the item and its ancestors" do
      account = account_row()
      root = item_row()
      child = item_row(root)
      membership_row(account, root, "read")
      membership_row(account, child, "admin")

      assert effective_permission(root, account) == :read
      assert effective_permission(child, account) == :admin
    end

    test "only counts the given account's memberships" do
      account = account_row()
      other = account_row()
      root = item_row()
      membership_row(other, root, "admin")

      assert effective_permission(root, account) == nil
    end

    test "is nil on a public item without membership" do
      account = account_row()
      root = item_row()
      visibility_row(root, "public")

      assert effective_permission(root, account) == nil
    end
  end

  describe "get_item/2" do
    setup do
      # root
      # ├── child
      # │   └── hidden (hidden)
      # │       └── under_hidden
      # public (public)
      # └── public_child
      root = item_row()
      child = item_row(root)
      hidden = item_row(child)
      under_hidden = item_row(hidden)
      public = item_row()
      public_child = item_row(public)
      visibility_row(hidden, "hidden")
      visibility_row(public, "public")

      reader = account_row()
      writer = account_row()
      membership_row(reader, root, "read")
      membership_row(writer, child, "write")

      %{
        root: root,
        child: child,
        hidden: hidden,
        under_hidden: under_hidden,
        public: public,
        public_child: public_child,
        reader: actor(reader),
        writer: actor(writer),
        stranger: actor(account_row())
      }
    end

    test "a membership on an ancestor lets the account read the item", ctx do
      assert {:ok, %Item{id: id}} = Items.get_item(ctx.child.id, actor: ctx.reader)
      assert id == ctx.child.id
    end

    test "a reader can't read a Hidden Item or what sits below it", ctx do
      assert_forbidden(Items.get_item(ctx.hidden.id, actor: ctx.reader))
      assert_forbidden(Items.get_item(ctx.under_hidden.id, actor: ctx.reader))
    end

    test "write permission lets the account read Hidden Items", ctx do
      assert {:ok, _} = Items.get_item(ctx.hidden.id, actor: ctx.writer)
      assert {:ok, _} = Items.get_item(ctx.under_hidden.id, actor: ctx.writer)
    end

    test "anyone can read a public item and what sits below it", ctx do
      for actor <- [ctx.stranger, nil], item <- [ctx.public, ctx.public_child] do
        assert {:ok, _} = Items.get_item(item.id, actor: actor)
      end
    end

    test "an account without permission gets Forbidden (403)", ctx do
      assert_forbidden(Items.get_item(ctx.root.id, actor: ctx.stranger))
      assert_forbidden(Items.get_item(ctx.root.id, actor: nil))
    end

    test "a missing item is NotFound (404), even for an account with access elsewhere", ctx do
      assert_not_found(Items.get_item(Ecto.UUID.generate(), actor: ctx.reader))
    end

    test "a soft-deleted item is NotFound (404)", ctx do
      deleted = item_row(ctx.root, %{deleted_at: DateTime.utc_now()})

      assert_not_found(Items.get_item(deleted.id, actor: ctx.reader))
    end
  end

  describe "reading items" do
    test "lists only the items the actor can read" do
      root = item_row()
      hidden = item_row(root)
      other = item_row()
      visibility_row(hidden, "hidden")
      reader = account_row()
      membership_row(reader, root, "read")

      ids = Item |> Ash.read!(actor: actor(reader)) |> MapSet.new(& &1.id)

      assert root.id in ids
      refute hidden.id in ids
      refute other.id in ids
    end
  end

  defp actor(account_id), do: Ash.get!(Account, account_id)

  defp assert_forbidden(result) do
    assert {:error, %Ash.Error.Forbidden{}} = result
  end

  defp assert_not_found(result) do
    assert {:error, %Ash.Error.Invalid{errors: errors}} = result
    assert Enum.any?(errors, &match?(%Ash.Error.Query.NotFound{}, &1))
  end
end
