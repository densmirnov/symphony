defmodule SymphonyElixir.StateStore do
  @moduledoc """
  Lightweight JSON state persistence with atomic file replacement.
  """

  @schema_version 1

  @spec load(Path.t()) :: {:ok, map()} | {:error, term()} | :missing
  def load(path) when is_binary(path) do
    case File.read(path) do
      {:ok, body} ->
        decode_payload(body)

      {:error, :enoent} ->
        :missing

      {:error, reason} ->
        {:error, reason}
    end
  end

  def load(_path), do: {:error, :invalid_path}

  @spec save(Path.t(), map()) :: :ok | {:error, term()}
  def save(path, payload) when is_binary(path) and is_map(payload) do
    directory = Path.dirname(path)
    basename = Path.basename(path)
    temp_path = Path.join(directory, ".#{basename}.tmp-#{System.unique_integer([:positive])}")
    encoded_payload = normalize_payload(payload)

    with :ok <- File.mkdir_p(directory),
         {:ok, body} <- Jason.encode(encoded_payload),
         :ok <- File.write(temp_path, body),
         :ok <- File.rename(temp_path, path) do
      :ok
    else
      {:error, reason} ->
        _ = File.rm(temp_path)
        {:error, reason}

      error ->
        _ = File.rm(temp_path)
        {:error, error}
    end
  end

  def save(_path, _payload), do: {:error, :invalid_payload}

  defp normalize_payload(payload) do
    payload
    |> Map.delete(:schema_version)
    |> Map.put("schema_version", @schema_version)
  end

  defp decode_payload(body) do
    case Jason.decode(body) do
      {:ok, %{} = payload} ->
        validate_schema(payload)

      {:ok, _other} ->
        {:error, :invalid_json}

      {:error, _reason} ->
        {:error, :invalid_json}
    end
  end

  defp validate_schema(%{"schema_version" => @schema_version} = payload), do: {:ok, payload}
  defp validate_schema(%{"schema_version" => version}) when is_integer(version), do: {:error, {:unsupported_schema_version, version}}
  defp validate_schema(_payload), do: {:error, :invalid_schema_version}
end
