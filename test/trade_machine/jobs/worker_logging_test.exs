defmodule TradeMachine.Jobs.WorkerLoggingTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias TradeMachine.Jobs.DiscordWorker
  alias TradeMachine.Jobs.EmailWorker

  test "email worker does not log action URLs for valid or invalid arguments" do
    secret_url = "https://example.test/trade?token=private-test-token"

    for args <- [
          %{
            "email_type" => "unknown",
            "data" => "user",
            "env" => "staging",
            "accept_url" => secret_url
          },
          %{"email_type" => "trade_request", "accept_url" => secret_url}
        ] do
      log =
        capture_log([level: :info], fn ->
          assert {:error, _} = EmailWorker.perform(%Oban.Job{id: 1, args: args})
        end)

      refute log =~ secret_url
      refute log =~ "private-test-token"
    end
  end

  test "invalid Discord job does not log action URLs" do
    log =
      capture_log([level: :info], fn ->
        assert {:error, :invalid_args} =
                 DiscordWorker.perform(%Oban.Job{
                   id: 2,
                   args: %{"accept_url" => "https://example.test/?token=private-test-token"}
                 })
      end)

    refute log =~ "private-test-token"
  end
end
