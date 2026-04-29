defmodule SymphonyElixirWeb.ObservabilityApiController do
  @moduledoc """
  JSON API for Symphony observability data.
  """

  use Phoenix.Controller, formats: [:json]

  alias Plug.Conn
  alias SymphonyElixir.ShareOfVoice
  alias SymphonyElixirWeb.{Endpoint, Presenter}

  @spec state(Conn.t(), map()) :: Conn.t()
  def state(conn, _params) do
    json(conn, Presenter.state_payload(orchestrator(), snapshot_timeout_ms()))
  end

  @spec issue(Conn.t(), map()) :: Conn.t()
  def issue(conn, %{"issue_identifier" => issue_identifier}) do
    case Presenter.issue_payload(issue_identifier, orchestrator(), snapshot_timeout_ms()) do
      {:ok, payload} ->
        json(conn, payload)

      {:error, :issue_not_found} ->
        error_response(conn, 404, "issue_not_found", "Issue not found")
    end
  end

  @spec refresh(Conn.t(), map()) :: Conn.t()
  def refresh(conn, _params) do
    case Presenter.refresh_payload(orchestrator()) do
      {:ok, payload} ->
        conn
        |> put_status(202)
        |> json(payload)

      {:error, :unavailable} ->
        error_response(conn, 503, "orchestrator_unavailable", "Orchestrator is unavailable")
    end
  end

  @spec share_of_voice(Conn.t(), map()) :: Conn.t()
  def share_of_voice(conn, _params) do
    case authorize_enterprise_api(conn) do
      :ok ->
        case ShareOfVoice.payload(sov_filters(conn.query_string)) do
          {:ok, payload} ->
            json(conn, payload)

          {:error, :brand_not_found} ->
            error_response(conn, 404, "brand_not_found", "Brand SOV data not found")
        end

      {:error, :missing_api_key_config} ->
        error_response(
          conn,
          503,
          "enterprise_api_key_unconfigured",
          "Enterprise API key is not configured"
        )

      {:error, :unauthorized} ->
        conn
        |> put_resp_header("www-authenticate", ~s(Bearer scope="enterprise:sov:read"))
        |> error_response(401, "unauthorized", "Valid Enterprise API key required")
    end
  end

  @spec method_not_allowed(Conn.t(), map()) :: Conn.t()
  def method_not_allowed(conn, _params) do
    error_response(conn, 405, "method_not_allowed", "Method not allowed")
  end

  @spec not_found(Conn.t(), map()) :: Conn.t()
  def not_found(conn, _params) do
    error_response(conn, 404, "not_found", "Route not found")
  end

  defp error_response(conn, status, code, message) do
    conn
    |> put_status(status)
    |> json(%{error: %{code: code, message: message}})
  end

  defp authorize_enterprise_api(conn) do
    with {:ok, configured_api_key} <- configured_enterprise_api_key(),
         ^configured_api_key <- request_api_key(conn) do
      :ok
    else
      {:error, :missing_api_key_config} -> {:error, :missing_api_key_config}
      _ -> {:error, :unauthorized}
    end
  end

  defp configured_enterprise_api_key do
    api_key =
      Endpoint.config(:enterprise_api_key) ||
        System.get_env("NVIDIA_SOV_API_KEY") ||
        System.get_env("ENTERPRISE_API_KEY")

    if is_binary(api_key) and api_key != "" do
      {:ok, api_key}
    else
      {:error, :missing_api_key_config}
    end
  end

  defp request_api_key(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> api_key | _] -> api_key
      _ -> conn |> get_req_header("x-api-key") |> List.first()
    end
  end

  defp sov_filters(query_string) do
    decoded = query_string |> URI.query_decoder() |> Enum.to_list()

    [
      brand_id: first_query_value(decoded, "brand_id"),
      organization_id: first_query_value(decoded, "organization_id"),
      product_ids: product_ids(decoded)
    ]
  end

  defp first_query_value(decoded_query, key) do
    decoded_query
    |> Enum.find_value(fn
      {^key, value} -> String.trim(value)
      _other -> nil
    end)
    |> blank_to_nil()
  end

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  defp product_ids(decoded_query) do
    decoded_query
    |> Enum.flat_map(fn
      {"product_ids", value} -> split_product_ids(value)
      {"product_ids[]", value} -> split_product_ids(value)
      _other -> []
    end)
    |> Enum.uniq()
  end

  defp split_product_ids(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp orchestrator do
    Endpoint.config(:orchestrator) || SymphonyElixir.Orchestrator
  end

  defp snapshot_timeout_ms do
    Endpoint.config(:snapshot_timeout_ms) || 15_000
  end
end
