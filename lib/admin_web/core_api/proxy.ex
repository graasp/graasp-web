defmodule AdminWeb.CoreApi.Proxy do
  @moduledoc """
  Sends every `/api` request that admin doesn't serve to core, unchanged
  (ADR 0004, amended by ADR 0008).

  It sits in `AdminWeb.Endpoint` right after `Plug.Telemetry`, before the
  parsers, `Plug.MethodOverride`, `Plug.Head` and the session, so request
  bodies are still unread and HEAD is still HEAD. For each `/api` request:

    * a route under `scope "/api"` in the router is a Ported Route: the
      request goes on through the endpoint and admin serves it;
    * a websocket route goes on too: websockets stay on core through the
      load balancer, and the router answers 404 if one ever reaches admin;
    * anything else is streamed to core and core's answer is streamed back.

  The proxy is a transparent byte pipe: no redirects, no retries, both
  bodies streamed, hop-by-hop headers dropped, every other header kept both
  ways (`Host`, `Origin`, `Authorization`, `Cookie`, `Set-Cookie`, CORS),
  `X-Forwarded-For` appended, and Bandit's compression turned off so core's
  `content-encoding` and `content-length` survive. Uploads and exports use
  their own Finch pool with a long timeout. When core can't be reached the
  answer is 502, when it is too slow 504, in core's Fastify error shape.
  Finch is called directly rather than through Req, which buffers request
  bodies and retries.

  Every `/api` request runs in an `[:admin, :proxy, :request]` telemetry span
  whose metadata has the core route template (`route`, `"unknown"` when no
  template matches), `method`, `status` and `backend` (`"core"`/`"admin"`).

  ## Options

  Read from `config :admin, #{inspect(__MODULE__)}` on every request, then
  overridden by the plug's own options:

    * `:core_url` - core's base URL, defaults to `config :admin, :backend_origin`
    * `:forward` - when false (in tests), unported requests are not sent to
      core: they get a 501 and `conn.private[:core_api_unported]` is set, so
      the contract tests report their scenarios as pending (ADR 0007)
    * `:maintenance` - when true, every `/api` request gets a 503
    * `:timeout` - how long to wait for core, 15 s by default
    * `:long_timeout` - the same for uploads and exports, 10 min by default
    * `:route_timeouts` - per route overrides, as `%{"POST /api/items/upload" => ms}`
    * `:router` - the router deciding what is ported, `AdminWeb.Router` by default
  """

  @behaviour Plug

  import Plug.Conn

  alias AdminWeb.CoreApi.RouteTemplates
  alias Plug.Conn.Status
  alias Plug.Conn.Utils

  require Logger

  @finch __MODULE__.Finch
  @long_finch __MODULE__.LongFinch

  @default_timeout 15_000
  @default_long_timeout 600_000

  # request bodies are read and sent to core in chunks of at most this size
  @body_chunk 1_000_000

  # uploads and exports: they get their own pool and the long timeout
  @long_routes MapSet.new([
                 "POST /api/items/upload",
                 "POST /api/items/with-thumbnail",
                 "POST /api/items/folders-with-thumbnail",
                 "POST /api/items/h5p-import",
                 "POST /api/items/zip-import",
                 "POST /api/items/:id/thumbnails",
                 "POST /api/items/:id/invitations/upload-csv",
                 "POST /api/items/:id/invitations/upload-csv-template",
                 "POST /api/members/avatar",
                 "POST /api/app-items/app-data/upload",
                 "POST /api/app-items/app-settings/upload",
                 "GET /api/items/:itemId/download-file",
                 "POST /api/items/:itemId/graasp-export",
                 "POST /api/items/:id/actions/export",
                 "POST /api/members/export-data"
               ])

  # RFC 9110 §7.6.1, plus the legacy `proxy-connection`
  @hop_by_hop ~w(connection keep-alive proxy-connection proxy-authenticate proxy-authorization te trailer transfer-encoding upgrade)

  @doc "The route templates (`METHOD /path`) served on the long pool."
  @spec long_routes() :: MapSet.t(String.t())
  def long_routes, do: @long_routes

  @doc "Child specs for the two Finch pools the proxy sends requests on."
  @spec child_specs() :: [Supervisor.child_spec()]
  def child_specs do
    # core (Fastify) keeps idle connections 72 s: drop ours well before, so a
    # request never goes out on a connection core is closing
    pool = [conn_max_idle_time: 30_000]

    [
      Supervisor.child_spec({Finch, name: @finch, pools: %{default: [size: 100] ++ pool}},
        id: @finch
      ),
      Supervisor.child_spec(
        {Finch, name: @long_finch, pools: %{default: [size: 50] ++ pool}},
        id: @long_finch
      )
    ]
  end

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(%Plug.Conn{path_info: ["api" | _rest]} = conn, opts) do
    opts = Keyword.merge(Application.get_env(:admin, __MODULE__, []), opts)
    match = RouteTemplates.lookup(conn.method, conn.path_info)

    route =
      case match do
        {_kind, template} -> template
        :unknown -> "unknown"
      end

    metadata = %{route: route, method: conn.method}

    cond do
      opts[:maintenance] ->
        span(metadata, "admin", fn -> send_error(conn, 503, "Graasp is under maintenance") end)

      websocket?(match) or ported?(conn, opts) ->
        serve_in_admin(conn, metadata)

      opts[:forward] == false ->
        span(metadata, "core", fn -> refuse(conn) end)

      true ->
        span(metadata, "core", fn -> forward(conn, route, opts) end)
    end
  end

  def call(conn, _opts), do: conn

  defp websocket?(match), do: match_kind(match) == :websocket

  defp match_kind({kind, _template}), do: kind
  defp match_kind(:unknown), do: nil

  # A Ported Route is a route of the router under `scope "/api"`. HEAD is
  # looked up as GET because `Plug.Head`, further down, turns it into one.
  defp ported?(conn, opts) do
    method = if conn.method == "HEAD", do: "GET", else: conn.method
    router = Keyword.get(opts, :router, AdminWeb.Router)

    case Phoenix.Router.route_info(router, method, conn.request_path, conn.host) do
      %{route: "/api" <> _rest} -> true
      _no_route -> false
    end
  end

  ## Telemetry

  defp span(metadata, backend, fun) do
    metadata = Map.put(metadata, :backend, backend)

    :telemetry.span([:admin, :proxy, :request], metadata, fn ->
      conn = fun.()
      {conn, Map.put(metadata, :status, conn.status)}
    end)
  end

  # The span of a ported request ends when admin sends its response.
  defp serve_in_admin(conn, metadata) do
    metadata = Map.put(metadata, :backend, "admin")
    start = System.monotonic_time()

    :telemetry.execute(
      [:admin, :proxy, :request, :start],
      %{system_time: System.system_time(), monotonic_time: start},
      metadata
    )

    register_before_send(conn, fn conn ->
      stop = System.monotonic_time()

      :telemetry.execute(
        [:admin, :proxy, :request, :stop],
        %{duration: stop - start, monotonic_time: stop},
        Map.put(metadata, :status, conn.status)
      )

      conn
    end)
  end

  ## Forwarding

  defp refuse(conn) do
    conn
    |> put_private(:core_api_unported, true)
    |> send_error(
      501,
      "#{conn.method} #{conn.request_path} is not ported, and the proxy does not forward in tests"
    )
  end

  defp forward(conn, route, opts) do
    template = "#{conn.method} #{route}"
    long? = MapSet.member?(@long_routes, template)
    finch = if long?, do: @long_finch, else: @finch

    timeout =
      get_in(opts, [:route_timeouts, template]) ||
        if long?,
          do: Keyword.get(opts, :long_timeout, @default_long_timeout),
          else: Keyword.get(opts, :timeout, @default_timeout)

    request =
      Finch.build(conn.method, core_url(conn, opts), request_headers(conn), request_body(conn))

    state = %{conn: conn, status: nil, body: :unread, client_error: nil}

    case stream(request, finch, state, timeout) do
      {:ok, %{conn: %{state: state} = conn}} when state in [:chunked, :sent] ->
        halt(conn)

      {:ok, %{conn: conn, status: status}} ->
        # core answered without headers being relayed (cannot happen with HTTP/1)
        conn |> send_error(502, "Core sent an incomplete response (status #{inspect(status)})")

      {:error, error, state} ->
        upstream_failed(state, error)
    end
  end

  # Every connection of the pool busy for longer than Finch's pool timeout:
  # Finch raises, which would otherwise be a 500 outside core's error shape.
  defp stream(request, finch, state, timeout) do
    Finch.stream_while(request, finch, state, &relay/2, receive_timeout: timeout)
  rescue
    error in RuntimeError ->
      if String.starts_with?(error.message, "Finch was unable to provide a connection"),
        do: {:error, %Finch.Error{reason: :pool_timeout}, state},
        else: reraise(error, __STACKTRACE__)
  end

  defp core_url(conn, opts) do
    base =
      Keyword.get_lazy(opts, :core_url, fn -> Application.fetch_env!(:admin, :backend_origin) end)

    query = if conn.query_string == "", do: "", else: "?" <> conn.query_string

    String.trim_trailing(base, "/") <> conn.request_path <> query
  end

  defp request_headers(conn) do
    forwarded_for =
      case get_req_header(conn, "x-forwarded-for") do
        [] -> peer(conn)
        values -> Enum.join(values, ", ") <> ", " <> peer(conn)
      end

    conn.req_headers
    |> drop_hop_by_hop()
    |> Enum.reject(fn {name, _value} -> name == "x-forwarded-for" end)
    |> Kernel.++([{"x-forwarded-for", forwarded_for}])
  end

  defp peer(conn), do: conn.remote_ip |> :inet.ntoa() |> to_string()

  # Drops the hop-by-hop headers, and any header the `connection` header names.
  defp drop_hop_by_hop(headers) do
    named =
      for {"connection", value} <- headers,
          name <- Utils.list(value),
          do: String.downcase(name)

    Enum.reject(headers, fn {name, _value} -> name in @hop_by_hop or name in named end)
  end

  # A request has a body when it says so; reading it streams it to core in chunks.
  defp request_body(conn) do
    has_body? =
      get_req_header(conn, "transfer-encoding") != [] or
        get_req_header(conn, "content-length") not in [[], ["0"]]

    if has_body?, do: {:stream, &read_chunk/1}, else: nil
  end

  defp read_chunk(%{body: :done} = state), do: {:done, state}

  defp read_chunk(%{conn: conn} = state) do
    case read_body(conn, length: @body_chunk, read_length: @body_chunk) do
      {:more, data, conn} -> {:data, data, %{state | conn: conn}}
      {:ok, data, conn} -> {:data, data, %{state | conn: conn, body: :done}}
      {:error, reason} -> {:halt, %{state | client_error: reason}}
    end
  end

  # Relays core's response as it arrives: status, then headers (which start
  # the response to the client), then each body chunk.
  defp relay({:status, status}, state), do: {:cont, %{state | status: status}}

  defp relay({:headers, headers}, %{conn: conn, status: status} = state) do
    resp_headers =
      headers
      |> Enum.map(fn {name, value} -> {String.downcase(name), value} end)
      |> drop_hop_by_hop()

    conn = without_compression(%{conn | resp_headers: resp_headers})

    # A response without a body goes out whole, so Bandit gives it no chunked framing
    conn =
      if conn.method == "HEAD" or status in 100..199 or status in [204, 304],
        do: send_resp(conn, status, ""),
        else: send_chunked(conn, status)

    {:cont, %{state | conn: conn}}
  end

  defp relay({:data, data}, %{conn: conn} = state) do
    case chunk(conn, data) do
      {:ok, conn} -> {:cont, %{state | conn: conn}}
      # the client went away: stop reading from core
      {:error, _reason} -> {:halt, state}
    end
  end

  defp relay({:trailers, _trailers}, state), do: {:cont, state}

  # Core's headers and body bytes go out as they are: Bandit must not compress
  # (or add `vary`), which it decides from its adapter's options.
  defp without_compression(%Plug.Conn{adapter: {Bandit.Adapter, adapter}} = conn) do
    http = Keyword.put(adapter.opts.http, :compress, false)
    adapter = %{adapter | content_encoding: nil, opts: %{adapter.opts | http: http}}
    %{conn | adapter: {Bandit.Adapter, adapter}}
  end

  defp without_compression(conn), do: conn

  defp upstream_failed(%{client_error: reason, conn: conn}, _error) when reason != nil do
    send_error(conn, 400, "The request body could not be read: #{inspect(reason)}")
  end

  defp upstream_failed(%{conn: %{state: :sent} = conn}, _error), do: halt(conn)

  defp upstream_failed(%{conn: %{state: :chunked}}, error) do
    # the response has started: the only way left to tell the client is to
    # cut the connection, so it doesn't take a truncated body for a whole one
    raise __MODULE__.AbortedError, error
  end

  defp upstream_failed(%{conn: conn}, %{__exception__: true, reason: reason})
       when reason in [:timeout, :pool_timeout] do
    send_error(conn, 504, "Core did not answer in time")
  end

  defp upstream_failed(%{conn: conn}, error) do
    Logger.warning("Proxy could not reach core: #{inspect(error)}")
    send_error(conn, 502, "Core could not be reached")
  end

  # Core's Fastify error shape
  defp send_error(conn, status, message) do
    body =
      Jason.encode!(%{
        statusCode: status,
        error: Status.reason_phrase(status),
        message: message
      })

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, body)
    |> halt()
  end
end
