defmodule AdminWeb.CoreApi.Proxy.AbortedError do
  @moduledoc """
  Raised by `AdminWeb.CoreApi.Proxy` when core fails after the response has
  started: the connection is cut so the client doesn't take a truncated body
  for a whole one.
  """

  defexception [:reason]

  @impl Exception
  def exception(reason), do: %__MODULE__{reason: reason}

  @impl Exception
  def message(%__MODULE__{reason: reason}) do
    detail = if is_exception(reason), do: Exception.message(reason), else: inspect(reason)
    "core's response was cut off after it started: #{detail}"
  end
end
