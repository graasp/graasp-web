defmodule AdminWeb.CoreApi.RouteTemplates do
  @moduledoc """
  Core's route templates (`/api/items/:id`), generated at compile time from the
  core inventory in `docs/core-inventory/routes.json`.

  The proxy plug (`AdminWeb.CoreApi.Proxy`) tags its telemetry span with the
  template a request matches, and leaves websocket routes alone. Regenerating
  the inventory recompiles this module.

  Matching follows core's router (find-my-way): at each segment a static
  segment wins over a parameter, which wins over a wildcard. HEAD matches the
  GET route, as Fastify exposes HEAD for every GET.
  """

  @inventory Path.expand("../../../docs/core-inventory/routes.json", __DIR__)
  @external_resource @inventory

  @routes @inventory
          |> File.read!()
          |> Jason.decode!()
          |> Enum.map(&{&1["method"], &1["url"], &1["websocket"]})
          |> Enum.filter(fn {_method, url, _websocket} -> String.starts_with?(url, "/api") end)
          |> Enum.uniq_by(fn {method, url, _websocket} -> {method, url} end)
          |> Enum.sort_by(fn {_method, url, _websocket} ->
            url
            |> String.split("/", trim: true)
            |> Enum.map(fn
              "*" -> 2
              ":" <> _param -> 1
              _static -> 0
            end)
          end)

  @typedoc "What a request matches: an HTTP or websocket route template, or nothing"
  @type match :: {:http | :websocket, String.t()} | :unknown

  @doc """
  Finds the core route template for a method and a request's `path_info`.
  """
  @spec lookup(String.t(), [String.t()]) :: match()
  def lookup("HEAD", path_info), do: lookup("GET", path_info)

  for {method, url, websocket} <- @routes do
    segments =
      url
      |> String.split("/", trim: true)
      |> Enum.map(fn
        ":" <> _param -> quote(do: _)
        segment -> segment
      end)

    # a trailing wildcard becomes the tail of the list: `["api", "docs", "static" | _]`
    pattern =
      case Enum.split(segments, -2) do
        {init, [last, "*"]} -> init ++ [{:|, [], [last, quote(do: _)]}]
        _no_wildcard -> segments
      end

    kind = if websocket, do: :websocket, else: :http

    def lookup(unquote(method), unquote(pattern)), do: {unquote(kind), unquote(url)}
  end

  def lookup(_method, _path_info), do: :unknown
end
