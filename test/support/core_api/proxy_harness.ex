defmodule AdminWeb.CoreApi.ProxyHarness do
  @moduledoc """
  Serves `AdminWeb.CoreApi.Proxy` on a real Bandit server in tests, with the
  given proxy options. A request the proxy lets through is answered
  `200 served by admin`, standing in for the rest of the endpoint.
  """

  @behaviour Plug

  alias AdminWeb.CoreApi.Proxy

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, opts) do
    conn = Proxy.call(conn, Proxy.init(opts))

    if conn.halted, do: conn, else: Plug.Conn.send_resp(conn, 200, "served by admin")
  end
end
