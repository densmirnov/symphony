defmodule SymphonyElixir.StateStoreTest do
  use ExUnit.Case, async: true

  alias SymphonyElixir.StateStore

  test "save and load roundtrip keeps persisted payload" do
    state_path = temp_state_path("roundtrip")

    payload = %{
      "saved_at_ms" => 1_739_000_000_000,
      "retry_attempts" => %{
        "issue-1" => %{
          "attempt" => 2,
          "due_at_unix_ms" => 1_739_000_005_000,
          "identifier" => "MT-1",
          "error" => "boom"
        }
      },
      "codex_totals" => %{
        "input_tokens" => 3,
        "output_tokens" => 4,
        "total_tokens" => 7,
        "seconds_running" => 11
      }
    }

    assert :ok = StateStore.save(state_path, payload)
    assert {:ok, loaded_payload} = StateStore.load(state_path)

    assert loaded_payload["schema_version"] == 1
    assert loaded_payload["saved_at_ms"] == payload["saved_at_ms"]
    assert loaded_payload["retry_attempts"] == payload["retry_attempts"]
    assert loaded_payload["codex_totals"] == payload["codex_totals"]
  end

  test "load returns :missing when state file does not exist" do
    assert :missing = StateStore.load(temp_state_path("missing"))
  end

  test "load returns invalid_json for malformed content" do
    state_path = temp_state_path("invalid-json")
    File.write!(state_path, "{not valid json")

    assert {:error, :invalid_json} = StateStore.load(state_path)
  end

  defp temp_state_path(suffix) do
    Path.join(
      System.tmp_dir!(),
      "symphony-elixir-state-store-#{suffix}-#{System.unique_integer([:positive])}.json"
    )
  end
end
