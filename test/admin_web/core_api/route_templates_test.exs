defmodule AdminWeb.CoreApi.RouteTemplatesTest do
  use ExUnit.Case, async: true

  alias AdminWeb.CoreApi.Proxy
  alias AdminWeb.CoreApi.RouteTemplates

  defp lookup(method, path),
    do: RouteTemplates.lookup(method, String.split(path, "/", trim: true))

  test "matches a parametric path to its core route template" do
    assert lookup("GET", "/api/items/0b3bb1a2-6bd8-4b1d-9bd5-1f0b1c43d8b0") ==
             {:http, "/api/items/:id"}
  end

  test "a static segment wins over a parameter, as in core's router" do
    assert lookup("POST", "/api/items/upload") == {:http, "/api/items/upload"}
    assert lookup("POST", "/api/items/folders") == {:http, "/api/items/folders"}
  end

  test "a wildcard template matches any rest of the path" do
    assert lookup("GET", "/api/docs/static/css/swagger-ui.css") == {:http, "/api/docs/static/*"}
    assert lookup("GET", "/api/docs/static/index.html") == {:http, "/api/docs/static/index.html"}
  end

  test "HEAD uses the template of the GET route, as Fastify exposes HEAD for every GET" do
    assert lookup("HEAD", "/api/items/123") == {:http, "/api/items/:id"}
  end

  test "websocket routes are told apart" do
    assert lookup("GET", "/api/ws") == {:websocket, "/api/ws"}
    assert lookup("GET", "/api/items/pages/123/ws") == {:websocket, "/api/items/pages/:id/ws"}
  end

  test "a path or method core does not serve is unknown" do
    assert lookup("GET", "/api/does-not-exist") == :unknown
    assert lookup("PUT", "/api/items/123") == :unknown
  end

  test "every route on the proxy's long pool is a core route template" do
    for route <- Proxy.long_routes() do
      [method, template] = String.split(route, " ")
      path = String.replace(template, ~r/:\w+/, "some-id")

      assert lookup(method, path) == {:http, template}, "#{route} is not a core route"
    end
  end
end
