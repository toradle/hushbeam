defmodule Hushbeam.Router do
  @behaviour Plug
  import Plug.Conn
  def init(opts), do: opts

  def call(conn, opts) do
    conn =
      conn
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header(
        "content-security-policy",
        "default-src 'self'; frame-ancestors 'none'; base-uri 'none'"
      )
      |> put_resp_header("x-content-type-options", "nosniff")

    hub = Keyword.get(opts, :hub, Hushbeam.Hub)

    case {conn.method, conn.request_path} do
      {"GET", path} when path in ["/", "/app.js", "/style.css"] ->
        asset = if path == "/", do: "index.html", else: String.trim_leading(path, "/")

        conn
        |> put_resp_content_type(MIME.from_path(asset))
        |> send_file(200, Application.app_dir(:hushbeam, "priv/web/" <> asset))

      {"GET", "/mcp"} ->
        send_resp(conn, 405, "")

      {"POST", path} when path in ["/v1", "/mcp"] ->
        with ["Bearer " <> token] <- get_req_header(conn, "authorization"),
             true <- same_origin?(conn),
             {:ok, body, conn} <- read_body(conn, length: 32768, read_length: 32768),
             {:ok, data} when is_map(data) <- JSON.decode(body) do
          result =
            if path == "/mcp",
              do: Hushbeam.MCP.handle(hub, token, data),
              else: Hushbeam.Hub.request(hub, token, data)

          respond(conn, result)
        else
          [] -> respond(conn, {:error, :unauthorized})
          _ -> respond(conn, {:error, :invalid})
        end

      _ ->
        send_resp(conn, 404, "")
    end
  end

  defp same_origin?(conn) do
    case get_req_header(conn, "origin") do
      [] ->
        true

      [origin] ->
        origin in [
          "http://" <> List.first(get_req_header(conn, "host"), ""),
          "https://" <> List.first(get_req_header(conn, "host"), "")
        ]

      _ ->
        false
    end
  end

  defp respond(conn, :accepted), do: send_resp(conn, 202, "")
  defp respond(conn, {:ok, result}), do: json(conn, 200, result)

  defp respond(conn, {:error, reason}),
    do:
      json(
        conn,
        Map.get(%{unauthorized: 401, forbidden: 403, full: 429, busy: 503}, reason, 400),
        %{error: reason}
      )

  defp json(conn, status, value),
    do:
      conn |> put_resp_content_type("application/json") |> send_resp(status, JSON.encode!(value))
end
