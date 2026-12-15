defmodule Hushbeam.Gateway do
  @moduledoc "Fixed destinations, server-side credentials and no redirects or automatic retries."
  def permitted?(tool, who) do
    is_map(tool) and who in Map.get(tool, "allow", [])
  end

  def run(tool, payload) do
    with %{"url" => "https://" <> _ = url, "secret_env" => name} <- tool,
         secret when is_binary(secret) and secret != "" <- System.get_env(name) do
      headers = [{~c"authorization", String.to_charlist("Bearer " <> secret)}]
      req = {String.to_charlist(url), headers, ~c"application/json", JSON.encode!(payload)}

      opts = [
        autoredirect: false,
        connect_timeout: 5000,
        timeout: 30000,
        ssl: [
          verify: :verify_peer,
          cacerts: :public_key.cacerts_get(),
          customize_hostname_check: [
            match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
          ]
        ]
      ]

      case :httpc.request(:post, req, opts, body_format: :binary) do
        {:ok, {{_, status, _}, _, body}} when status in 200..299 and byte_size(body) <= 8192 ->
          if String.valid?(body) and not String.contains?(body, secret),
            do: {"completed", body},
            else: {"failed", "Invalid or sensitive response"}

        {:ok, {{_, status, _}, _, _}} ->
          {"failed", "HTTP #{status} or response over 8 KiB"}

        _ ->
          {"failed", "Request failed. Check provider before retrying."}
      end
    else
      _ -> {"failed", "Tool unavailable or credential missing"}
    end
  rescue
    _ -> {"failed", "Tool request failed"}
  end
end
