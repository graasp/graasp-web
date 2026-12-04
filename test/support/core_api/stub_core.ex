defmodule AdminWeb.CoreApi.StubCore do
  @moduledoc """
  Stands in for core behind `AdminWeb.CoreApi.Proxy` in tests, served by a real
  Bandit server. Every request is reported to the test process as
  `{:core_hit, method, request_path}`.

    * `/api/gzipped`: a body core compressed itself, with its own
      `content-encoding` and `content-length`
    * `/api/slow`: answers after 500 ms
    * `/api/upload`: counts the request body without keeping it, reports the
      first chunk as `{:core_received_first_chunk, bytes}` and answers with the total
    * `/api/fixed`: the same JSON body every time, with two `Set-Cookie` and
      CORS headers
    * anything else: echoes the request as JSON (method, path, query,
      headers, body size and digest)
  """

  @behaviour Plug

  import Plug.Conn

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, opts) do
    send(opts[:test_pid], {:core_hit, conn.method, conn.request_path})
    respond(conn, opts)
  end

  defp respond(%{request_path: "/api/gzipped"} = conn, _opts) do
    body = :zlib.gzip(String.duplicate("compressed by core ", 100))

    conn
    |> put_resp_header("content-type", "text/plain")
    |> put_resp_header("content-encoding", "gzip")
    |> send_resp(200, body)
  end

  defp respond(%{request_path: "/api/slow"} = conn, _opts) do
    Process.sleep(500)
    send_resp(conn, 200, "late")
  end

  defp respond(%{request_path: "/api/upload"} = conn, opts) do
    {conn, size} = count_body(conn, 0, opts[:test_pid])
    send_resp(conn, 201, Integer.to_string(size))
  end

  defp respond(%{request_path: "/api/fixed"} = conn, _opts) do
    conn
    |> put_resp_content_type("application/json")
    |> prepend_resp_headers([
      {"set-cookie", "session=abc; Path=/; HttpOnly; SameSite=Lax"},
      {"set-cookie", "other=def; Path=/api; Secure"},
      {"access-control-allow-origin", "https://graasp.org"},
      {"access-control-allow-credentials", "true"}
    ])
    |> send_resp(200, ~s({"id":"fixed"}))
  end

  defp respond(conn, _opts) do
    {:ok, body, conn} = read_whole_body(conn, [])

    echo = %{
      method: conn.method,
      path: conn.request_path,
      query: conn.query_string,
      headers: Enum.map(conn.req_headers, &Tuple.to_list/1),
      body_size: byte_size(body),
      body_sha256: Base.encode16(:crypto.hash(:sha256, body), case: :lower)
    }

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(200, Jason.encode!(echo))
  end

  defp read_whole_body(conn, acc) do
    case read_body(conn) do
      {:ok, data, conn} -> {:ok, IO.iodata_to_binary([acc, data]), conn}
      {:more, data, conn} -> read_whole_body(conn, [acc, data])
    end
  end

  defp count_body(conn, size, test_pid) do
    {status, data, conn} = read_body(conn, length: 1_000_000, read_length: 1_000_000)

    if size == 0 and byte_size(data) > 0,
      do: send(test_pid, {:core_received_first_chunk, byte_size(data)})

    case status do
      :ok -> {conn, size + byte_size(data)}
      :more -> count_body(conn, size + byte_size(data), test_pid)
    end
  end
end
