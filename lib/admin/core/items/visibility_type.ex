defmodule Admin.Core.Items.VisibilityType do
  @moduledoc "core's `item_visibility_type` enum."
  use Ash.Type.Enum, values: [:public, :hidden]

  def storage_type, do: :item_visibility_type
end
