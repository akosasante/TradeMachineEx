defmodule TradeMachine.Tracing.ExporterStartupTest do
  use ExUnit.Case, async: false

  test "a fresh application exports spans after startup" do
    {:ok, listener} =
      :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}])

    on_exit(fn -> :gen_tcp.close(listener) end)
    {:ok, {_address, port}} = :inet.sockname(listener)

    code = """
    require OpenTelemetry.Tracer
    OpenTelemetry.Tracer.with_span("exporter-startup-regression", do: :ok)
    :otel_tracer_provider.force_flush()
    Process.sleep(3000)
    """

    child =
      Task.async(fn ->
        System.cmd("mix", ["run", "--no-compile", "-e", code],
          env: [
            {"MIX_ENV", "test"},
            {"ERL_FLAGS", "+S 2:2"},
            {"OTEL_TRACES_EXPORTER", "otlp"},
            {"OTEL_EXPORTER_OTLP_ENDPOINT", "http://127.0.0.1:#{port}"}
          ],
          stderr_to_stdout: true
        )
      end)

    assert {:ok, socket} = :gen_tcp.accept(listener, 15_000)
    {headers, body} = receive_request(socket, "")
    assert headers =~ "POST /v1/traces "
    assert body =~ "exporter-startup-regression"
    :ok = :gen_tcp.send(socket, "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n")
    :ok = :gen_tcp.close(socket)
    assert {_output, 0} = Task.await(child, 15_000)
  end

  defp receive_request(socket, data) do
    case :binary.split(data, "\r\n\r\n") do
      [headers, body] ->
        [_, length] = Regex.run(~r/content-length:\s*(\d+)/i, headers)
        {headers, receive_body(socket, body, String.to_integer(length))}

      [_partial_headers] ->
        {:ok, chunk} = :gen_tcp.recv(socket, 0, 10_000)
        receive_request(socket, data <> chunk)
    end
  end

  defp receive_body(_socket, body, length) when byte_size(body) >= length, do: body

  defp receive_body(socket, body, length) do
    {:ok, chunk} = :gen_tcp.recv(socket, 0, 10_000)
    receive_body(socket, body <> chunk, length)
  end
end
