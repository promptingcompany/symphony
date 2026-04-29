defmodule SymphonyElixir.ShareOfVoice do
  @moduledoc """
  Share of Voice payloads for the public API.
  """

  @required_scope "enterprise:sov:read"
  @default_brand_id "nvidia"

  @brands %{
    "nvidia" => %{
      brand: %{
        brand_id: "nvidia",
        brand_name: "NVIDIA",
        current_sov: 10.2
      },
      history: [
        %{date: "2026-01-31", sov: 8.9},
        %{date: "2026-02-28", sov: 9.4},
        %{date: "2026-03-31", sov: 9.8},
        %{date: "2026-04-29", sov: 10.2}
      ],
      products: [
        %{product_id: "nvidia-geforce-rtx-gpus", product_name: "GeForce RTX GPUs", sov: 12.7},
        %{product_id: "nvidia-blackwell", product_name: "NVIDIA Blackwell", sov: 11.4},
        %{product_id: "nvidia-cuda", product_name: "CUDA", sov: 10.9},
        %{product_id: "nvidia-dgx-cloud", product_name: "DGX Cloud", sov: 7.6},
        %{product_id: "nvidia-omniverse", product_name: "NVIDIA Omniverse", sov: 5.8}
      ]
    }
  }

  @spec payload(keyword()) :: {:ok, map()} | {:error, :brand_not_found}
  def payload(opts \\ []) do
    brand_id = opts |> Keyword.get(:brand_id, @default_brand_id) |> normalize_brand_id()
    product_ids = Keyword.get(opts, :product_ids, [])
    organization_id = Keyword.get(opts, :organization_id)

    case Map.fetch(@brands, brand_id) do
      {:ok, data} ->
        {products, unavailable_product_ids} = filter_products(data.products, product_ids)

        {:ok,
         %{
           brand: data.brand,
           history: data.history,
           products: products,
           meta: %{
             generated_at: DateTime.utc_now() |> DateTime.to_iso8601(),
             organization_id: organization_id,
             brand_id: brand_id,
             product_ids: product_ids,
             unavailable_product_ids: unavailable_product_ids,
             available_brand_ids: Map.keys(@brands),
             required_scope: @required_scope
           }
         }}

      :error ->
        {:error, :brand_not_found}
    end
  end

  @spec payload!(keyword()) :: map()
  def payload!(opts \\ []) do
    {:ok, payload} = payload(opts)
    payload
  end

  defp normalize_brand_id(nil), do: @default_brand_id
  defp normalize_brand_id(""), do: @default_brand_id
  defp normalize_brand_id(brand_id), do: brand_id

  defp filter_products(products, []), do: {products, []}

  defp filter_products(products, product_ids) do
    requested = MapSet.new(product_ids)

    products =
      Enum.filter(products, fn product ->
        MapSet.member?(requested, product.product_id)
      end)

    available_ids = MapSet.new(products, & &1.product_id)
    unavailable_product_ids = Enum.reject(product_ids, &MapSet.member?(available_ids, &1))

    {products, unavailable_product_ids}
  end
end
