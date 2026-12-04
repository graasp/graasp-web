defmodule AdminWeb.CoreApi.ProxyEndpointTest do
  # Through the whole endpoint, with the test config: the proxy never forwards.
  use AdminWeb.ConnCase, async: true

  test "an unported /api request is refused and marked unported, not forwarded", %{conn: conn} do
    conn = get(conn, "/api/items/0b3bb1a2-6bd8-4b1d-9bd5-1f0b1c43d8b0")

    assert conn.private[:core_api_unported]

    assert %{"statusCode" => 501, "error" => "Not Implemented", "message" => _} =
             json_response(conn, 501)
  end

  test "requests outside /api are left to admin's router", %{conn: conn} do
    conn = get(conn, "/up")

    refute conn.private[:core_api_unported]
    assert conn.status == 200
  end
end
