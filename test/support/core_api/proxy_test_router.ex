defmodule AdminWeb.CoreApi.ProxyTestRouter do
  @moduledoc """
  A router with one Ported Route, for `AdminWeb.CoreApi.Proxy` tests, since
  `AdminWeb.Router` has none yet. Its routes are only looked up, never called.
  """

  use Phoenix.Router

  scope "/api" do
    get "/items/:id", AdminWeb.CoreApi.ProxyTestRouter, :show
  end
end
