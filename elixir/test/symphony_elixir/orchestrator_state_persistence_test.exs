defmodule SymphonyElixir.OrchestratorStatePersistenceTest do
  use SymphonyElixir.TestSupport

  alias SymphonyElixir.StateStore

  test "restores retry queue across restart" do
    state_path = state_file_path()
    now_unix_ms = System.system_time(:millisecond)
    due_at_unix_ms = now_unix_ms + 60_000

    write_workflow_file!(Workflow.workflow_file_path(),
      tracker_kind: "memory",
      state_enabled: true,
      state_path: state_path
    )

    assert :ok =
             StateStore.save(state_path, %{
               "saved_at_ms" => now_unix_ms,
               "retry_attempts" => %{
                 "issue-retry" => %{
                   "attempt" => 3,
                   "due_at_unix_ms" => due_at_unix_ms,
                   "identifier" => "MT-188",
                   "error" => "agent exited: :boom"
                 }
               },
               "codex_totals" => %{
                 "input_tokens" => 0,
                 "output_tokens" => 0,
                 "total_tokens" => 0,
                 "seconds_running" => 0
               }
             })

    orchestrator_name = orchestrator_name("RetryRestore")
    {:ok, pid} = Orchestrator.start_link(name: orchestrator_name)
    stop_orchestrator_on_exit(pid)

    state = :sys.get_state(pid)

    assert %{
             attempt: 3,
             due_at_ms: due_at_ms,
             due_at_unix_ms: ^due_at_unix_ms,
             timer_ref: timer_ref,
             identifier: "MT-188",
             error: "agent exited: :boom"
           } = state.retry_attempts["issue-retry"]

    assert is_reference(timer_ref)
    assert is_integer(due_at_ms)

    remaining_ms = due_at_ms - System.monotonic_time(:millisecond)
    assert remaining_ms >= 55_000
    assert remaining_ms <= 60_500
  end

  test "invalid json does not crash orchestrator restore" do
    state_path = state_file_path()

    write_workflow_file!(Workflow.workflow_file_path(),
      tracker_kind: "memory",
      state_enabled: true,
      state_path: state_path
    )

    File.write!(state_path, "{invalid json")

    orchestrator_name = orchestrator_name("InvalidJson")

    capture_log(fn ->
      {:ok, pid} = Orchestrator.start_link(name: orchestrator_name)
      stop_orchestrator_on_exit(pid)

      state = :sys.get_state(pid)

      assert state.retry_attempts == %{}
      assert state.codex_totals == %{input_tokens: 0, output_tokens: 0, total_tokens: 0, seconds_running: 0}
    end)
  end

  test "restores codex totals from persisted state" do
    state_path = state_file_path()

    write_workflow_file!(Workflow.workflow_file_path(),
      tracker_kind: "memory",
      state_enabled: true,
      state_path: state_path
    )

    assert :ok =
             StateStore.save(state_path, %{
               "saved_at_ms" => System.system_time(:millisecond),
               "retry_attempts" => %{},
               "codex_totals" => %{
                 "input_tokens" => 11,
                 "output_tokens" => 7,
                 "total_tokens" => 18,
                 "seconds_running" => 42
               }
             })

    orchestrator_name = orchestrator_name("CodexTotals")
    {:ok, pid} = Orchestrator.start_link(name: orchestrator_name)
    stop_orchestrator_on_exit(pid)

    assert %{
             input_tokens: 11,
             output_tokens: 7,
             total_tokens: 18,
             seconds_running: 42
           } = :sys.get_state(pid).codex_totals

    assert %{
             codex_totals: %{
               input_tokens: 11,
               output_tokens: 7,
               total_tokens: 18,
               seconds_running: 42
             }
           } = Orchestrator.snapshot(orchestrator_name, 5_000)
  end

  defp state_file_path do
    Path.join(
      Path.dirname(Workflow.workflow_file_path()),
      "orchestrator-state-#{System.unique_integer([:positive])}.json"
    )
  end

  defp orchestrator_name(prefix) do
    Module.concat(
      __MODULE__,
      "#{prefix}Orchestrator#{System.unique_integer([:positive])}"
    )
  end

  defp stop_orchestrator_on_exit(pid) do
    on_exit(fn ->
      if Process.alive?(pid) do
        Process.exit(pid, :normal)
      end
    end)
  end
end
