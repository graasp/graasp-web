defmodule Admin.Core.Expressions.AncestorOrSelf do
  @moduledoc """
  `ancestor_or_self(ancestor, descendant)` in Ash expressions: true when the
  `ancestor` ltree path is `descendant` or one of its ancestors (ltree `@>`), so
  resources don't spell out the fragment.
  """
  use Ash.CustomExpression,
    name: :ancestor_or_self,
    arguments: [[AshPostgres.Ltree, AshPostgres.Ltree]]

  def expression(AshPostgres.DataLayer, [ancestor, descendant]) do
    {:ok, expr(fragment("? @> ?", ^ancestor, ^descendant))}
  end

  def expression(_data_layer, _args), do: :unknown
end
