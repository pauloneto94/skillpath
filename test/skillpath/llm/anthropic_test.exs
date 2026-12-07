defmodule Skillpath.LLM.AnthropicTest do
  use ExUnit.Case, async: true

  alias Skillpath.LLM.Anthropic

  @request %{
    system: "Answer in JSON.",
    prompt: "Say hi",
    schema: %{
      type: "object",
      properties: %{greeting: %{type: "string"}},
      required: ["greeting"],
      additionalProperties: false
    }
  }

  setup :verify_on_exit!

  defp verify_on_exit!(_context), do: Req.Test.verify_on_exit!()

  defp message(text, stop_reason \\ "end_turn") do
    %{
      "type" => "message",
      "stop_reason" => stop_reason,
      "content" => [
        %{"type" => "thinking", "thinking" => ""},
        %{"type" => "text", "text" => text}
      ]
    }
  end

  defp respond(conn, status, body \\ %{"type" => "error"}) do
    conn |> Plug.Conn.put_status(status) |> Req.Test.json(body)
  end

  test "sends a structured-output request and returns the decoded answer" do
    Req.Test.expect(Anthropic, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      body = JSON.decode!(raw)

      assert Plug.Conn.get_req_header(conn, "x-api-key") == ["test-key"]
      assert [_version] = Plug.Conn.get_req_header(conn, "anthropic-version")
      assert body["model"] == "claude-opus-5-5"
      assert body["system"] == "Answer in JSON."
      assert body["messages"] == [%{"role" => "user", "content" => "Say hi"}]
      assert body["output_config"]["format"]["type"] == "json_schema"
      assert body["output_config"]["format"]["schema"]["required"] == ["greeting"]
      assert body["fallbacks"] == "default"

      Req.Test.json(conn, message(~s({"greeting": "hi"})))
    end)

    assert {:ok, %{"greeting" => "hi"}} = Anthropic.complete(@request)
  end

  test "does not call the API without a key" do
    assert {:error, :not_configured} = Anthropic.complete(@request, api_key: nil)
    assert {:error, :not_configured} = Anthropic.complete(@request, api_key: "")
  end

  describe "retries" do
    test "a server error is retried once" do
      Req.Test.expect(Anthropic, &respond(&1, 500))
      Req.Test.expect(Anthropic, &Req.Test.json(&1, message(~s({"greeting": "hi"}))))

      assert {:ok, %{"greeting" => "hi"}} = Anthropic.complete(@request)
    end

    test "an overloaded API that stays overloaded is unavailable" do
      Req.Test.expect(Anthropic, 2, &respond(&1, 529))
      assert {:error, :unavailable} = Anthropic.complete(@request)
    end

    test "a rate limit that persists is reported as such" do
      Req.Test.expect(Anthropic, 2, &respond(&1, 429))
      assert {:error, :rate_limited} = Anthropic.complete(@request)
    end

    test "a client error is not retried" do
      Req.Test.expect(Anthropic, 1, &respond(&1, 400))
      assert {:error, {:http_error, 400}} = Anthropic.complete(@request)
    end

    test "a timeout is not retried" do
      Req.Test.expect(Anthropic, 1, &Req.Test.transport_error(&1, :timeout))
      assert {:error, :timeout} = Anthropic.complete(@request)
    end

    test "a dropped connection is retried, then reported" do
      Req.Test.expect(Anthropic, 2, &Req.Test.transport_error(&1, :econnrefused))
      assert {:error, :network} = Anthropic.complete(@request)
    end
  end

  describe "unusable answers" do
    test "text that is not JSON" do
      Req.Test.expect(Anthropic, &Req.Test.json(&1, message("Sure! Here you go.")))
      assert {:error, :invalid_json} = Anthropic.complete(@request)
    end

    test "JSON that is not an object" do
      Req.Test.expect(Anthropic, &Req.Test.json(&1, message("[1, 2]")))
      assert {:error, :invalid_json} = Anthropic.complete(@request)
    end

    test "a refusal" do
      Req.Test.expect(Anthropic, &Req.Test.json(&1, message("", "refusal")))
      assert {:error, :refusal} = Anthropic.complete(@request)
    end

    test "an answer cut off by max_tokens" do
      Req.Test.expect(Anthropic, &Req.Test.json(&1, message(~s({"greet), "max_tokens")))
      assert {:error, :truncated} = Anthropic.complete(@request)
    end

    test "an empty answer" do
      Req.Test.expect(Anthropic, &Req.Test.json(&1, message("  ")))
      assert {:error, :empty_response} = Anthropic.complete(@request)
    end
  end
end
