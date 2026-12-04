defmodule AdminWeb.CoreApi.ProxyTest do
  # Real Bandit servers on both sides: a client talks to the proxy, which talks to a stub core.
  use ExUnit.Case, async: true

  alias AdminWeb.CoreApi.ProxyHarness
  alias AdminWeb.CoreApi.ProxyTestRouter
  alias AdminWeb.CoreApi.StubCore

  @hop_by_hop ~w(connection keep-alive transfer-encoding)

  setup context do
    core_port = start_server(:core, {StubCore, test_pid: self()}, http_options: [compress: false])

    proxy_opts =
      Keyword.merge(
        [core_url: "http://127.0.0.1:#{core_port}", router: ProxyTestRouter, forward: true],
        context[:proxy_opts] || []
      )

    admin_port = start_server(:admin, {ProxyHarness, proxy_opts}, [])

    %{core: "http://127.0.0.1:#{core_port}", admin: "http://127.0.0.1:#{admin_port}"}
  end

  defp start_server(id, plug, opts) do
    pid =
      start_supervised!(
        Supervisor.child_spec(
          {Bandit, [plug: plug, port: 0, ip: :loopback, startup_log: false] ++ opts},
          id: id
        )
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(pid)
    port
  end

  defp request(base, opts) do
    Req.request!(
      [base_url: base, retry: false, redirect: false, raw: true, compressed: false] ++ opts
    )
  end

  defp end_to_end_headers(response) do
    response.headers
    |> Enum.flat_map(fn {name, values} -> Enum.map(values, &{name, &1}) end)
    |> Enum.reject(fn {name, _value} -> name in @hop_by_hop end)
    |> Enum.sort()
  end

  describe "an unported route" do
    test "reaches core with its method, path, query, headers and body unchanged", %{admin: admin} do
      body = String.duplicate("graasp", 10_000)

      response =
        request(admin,
          method: :patch,
          url: "/api/items/123?lang=fr&ids=a&ids=b",
          headers: [
            {"authorization", "Bearer token"},
            {"cookie", "session=abc"},
            {"origin", "https://builder.graasp.org"},
            {"content-type", "text/plain"},
            {"x-custom", "kept"},
            {"x-forwarded-for", "203.0.113.7"}
          ],
          body: body
        )

      assert response.status == 200
      assert_received {:core_hit, "PATCH", "/api/items/123"}

      echo = Jason.decode!(response.body)
      headers = Map.new(echo["headers"], fn [name, value] -> {name, value} end)

      assert echo["path"] == "/api/items/123"
      assert echo["query"] == "lang=fr&ids=a&ids=b"
      assert echo["body_size"] == byte_size(body)
      assert echo["body_sha256"] == Base.encode16(:crypto.hash(:sha256, body), case: :lower)

      assert headers["host"] == URI.parse(admin).authority
      assert headers["authorization"] == "Bearer token"
      assert headers["cookie"] == "session=abc"
      assert headers["origin"] == "https://builder.graasp.org"
      assert headers["content-type"] == "text/plain"
      assert headers["x-custom"] == "kept"
      assert headers["x-forwarded-for"] == "203.0.113.7, 127.0.0.1"
    end

    test "drops hop-by-hop request headers", %{admin: admin} do
      response =
        request(admin,
          url: "/api/items/123/children",
          headers: [{"connection", "keep-alive, x-hop"}, {"x-hop", "dropped"}, {"te", "trailers"}]
        )

      header_names = Enum.map(Jason.decode!(response.body)["headers"], &hd/1)

      refute "x-hop" in header_names
      refute "te" in header_names
    end

    test "comes back exactly as core sent it, Set-Cookie and CORS headers included", %{
      admin: admin,
      core: core
    } do
      opts = [url: "/api/fixed", headers: [{"accept-encoding", "gzip, deflate"}]]
      from_core = request(core, opts)
      through_admin = request(admin, opts)

      assert through_admin.status == from_core.status
      assert end_to_end_headers(through_admin) == end_to_end_headers(from_core)
      assert through_admin.headers["set-cookie"] |> length() == 2
      assert through_admin.headers["access-control-allow-origin"] == ["https://graasp.org"]
      assert through_admin.body == from_core.body
    end

    test "keeps core's content-encoding and content-length, without compressing again", %{
      admin: admin,
      core: core
    } do
      opts = [url: "/api/gzipped", headers: [{"accept-encoding", "gzip, deflate"}]]
      from_core = request(core, opts)
      through_admin = request(admin, opts)

      assert through_admin.headers["content-encoding"] == ["gzip"]
      assert through_admin.headers["content-length"] == from_core.headers["content-length"]
      assert end_to_end_headers(through_admin) == end_to_end_headers(from_core)
      assert through_admin.body == from_core.body
    end

    test "is never compressed by admin when core did not compress it", %{admin: admin} do
      response =
        request(admin, url: "/api/items/123/children", headers: [{"accept-encoding", "gzip"}])

      assert response.headers["content-encoding"] == nil
      assert {:ok, %{}} = Jason.decode(response.body)
    end

    test "forwards HEAD as HEAD", %{admin: admin} do
      response = request(admin, method: :head, url: "/api/items/123/children")

      assert response.status == 200
      assert_received {:core_hit, "HEAD", "/api/items/123/children"}
    end

    @tag timeout: 300_000
    test "streams a 1 GB upload to core without buffering it", %{admin: admin} do
      chunk = :binary.copy(<<0>>, 1_048_576)
      chunks = 1024
      test_pid = self()

      # core must see the start of the upload while the client is still sending it
      body =
        Stream.map(1..chunks, fn
          index when index == div(chunks, 2) ->
            receive do
              {:core_received_first_chunk, _bytes} -> send(test_pid, :streamed)
            after
              30_000 -> :buffered
            end

            chunk

          _index ->
            chunk
        end)

      response =
        request(admin,
          method: :post,
          url: "/api/upload",
          headers: [{"content-length", Integer.to_string(chunks * byte_size(chunk))}],
          body: body,
          receive_timeout: 120_000
        )

      assert response.status == 201
      assert response.body == Integer.to_string(chunks * byte_size(chunk))
      assert_received :streamed
    end
  end

  describe "a route ported under scope \"/api\"" do
    test "is served by admin and not forwarded", %{admin: admin} do
      response = request(admin, url: "/api/items/123")

      assert response.body == "served by admin"
      refute_received {:core_hit, _method, _path}
    end

    test "is served by admin for HEAD too", %{admin: admin} do
      response = request(admin, method: :head, url: "/api/items/123")

      assert response.status == 200
      refute_received {:core_hit, _method, _path}
    end
  end

  describe "core unavailable" do
    @tag proxy_opts: [core_url: "http://127.0.0.1:1"]
    test "a connection error answers 502 in core's error shape", %{admin: admin} do
      response = request(admin, url: "/api/members/current")

      assert response.status == 502
      assert ["application/json" <> _] = response.headers["content-type"]

      assert %{"statusCode" => 502, "error" => "Bad Gateway", "message" => _} =
               Jason.decode!(response.body)
    end

    @tag proxy_opts: [timeout: 100]
    test "a timeout answers 504 in core's error shape", %{admin: admin} do
      response = request(admin, url: "/api/slow")

      assert response.status == 504

      assert %{"statusCode" => 504, "error" => "Gateway Timeout", "message" => _} =
               Jason.decode!(response.body)
    end
  end

  describe "maintenance" do
    @tag proxy_opts: [maintenance: true]
    test "answers 503 for every /api request without reaching core or admin", %{admin: admin} do
      response = request(admin, url: "/api/items/123")

      assert response.status == 503

      assert %{"statusCode" => 503, "error" => "Service Unavailable"} =
               Jason.decode!(response.body)

      refute_received {:core_hit, _method, _path}
    end
  end

  describe "outside /api" do
    test "requests go on to admin untouched", %{admin: admin} do
      assert request(admin, url: "/apiary").body == "served by admin"
      assert request(admin, url: "/items/123").body == "served by admin"
      refute_received {:core_hit, _method, _path}
    end
  end

  describe "websocket routes" do
    test "are never forwarded: they stay on core through the load balancer", %{admin: admin} do
      assert request(admin, url: "/api/ws").body == "served by admin"
      refute_received {:core_hit, _method, _path}
    end
  end

  describe "telemetry" do
    setup do
      handler = "proxy-test-#{System.unique_integer()}"
      test_pid = self()

      :telemetry.attach(
        handler,
        [:admin, :proxy, :request, :stop],
        fn _event, measurements, metadata, _config ->
          send(test_pid, {:span, measurements, metadata})
        end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler) end)
    end

    test "a proxied request is tagged with its core route template", %{admin: admin} do
      request(admin, method: :patch, url: "/api/items/123")

      assert_receive {:span, %{duration: duration},
                      %{route: "/api/items/:id", method: "PATCH", status: 200, backend: "core"}}

      assert is_integer(duration)
    end

    test "a ported request is tagged with backend admin", %{admin: admin} do
      request(admin, url: "/api/items/123")

      assert_receive {:span, _measurements,
                      %{route: "/api/items/:id", method: "GET", status: 200, backend: "admin"}}
    end

    test "a path core has no template for is tagged route=unknown", %{admin: admin} do
      request(admin, url: "/api/not/a/core/route")

      assert_receive {:span, _measurements, %{route: "unknown", backend: "core", status: 200}}
    end

    @tag proxy_opts: [core_url: "http://127.0.0.1:1"]
    test "a request core could not answer carries the status admin gave", %{admin: admin} do
      request(admin, url: "/api/members/current")

      assert_receive {:span, _measurements, %{route: "/api/members/current", status: 502}}
    end
  end
end
