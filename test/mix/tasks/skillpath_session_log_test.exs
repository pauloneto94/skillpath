defmodule Mix.Tasks.Skillpath.SessionLogTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.Skillpath.SessionLog

  setup do
    %{redact: SessionLog.redactor(["Ada Lovelace", "Ada"])}
  end

  test "redacts e-mails, paths, names, ids and keys", %{redact: redact} do
    text =
      "Ada Lovelace (ada@example.com) ran /Users/ada/code/app/mix.exs and " <>
        "/private/tmp/claude-501/x/y.txt in session local_6f1c2b9e-1a2b-4c3d-8e9f-0a1b2c3d4e5f " <>
        "with sk-ant-api03-abcDEF_123 and ANTHROPIC_API_KEY=abc123; then Ada left. " <>
        ~s(Session: %{"_csrf_token" => "fakeSessionTok"} %{"_csrf_token" =&gt; "Zq9xY"})

    redacted = redact.(text)

    for leak <- ~w(Ada example.com /Users/ claude-501 6f1c2b9e abcDEF abc123 fakeSessionTok Zq9xY) do
      refute redacted =~ leak, "#{leak} leaked: #{redacted}"
    end

    assert redacted =~ "~/code/app/mix.exs"
    assert redacted =~ "ANTHROPIC_API_KEY=<redacted>"
  end

  test "keeps the conversation and drops reasoning and reminders", %{redact: redact} do
    entries = [
      %{
        "type" => "user",
        "message" => %{"content" => "Plan it<system-reminder>secret context</system-reminder>"}
      },
      %{
        "type" => "assistant",
        "message" => %{
          "content" => [
            %{"type" => "thinking", "thinking" => "private reasoning"},
            %{"type" => "text", "text" => "Here is the plan."},
            %{
              "type" => "tool_use",
              "name" => "Bash",
              "input" => %{"command" => "mix test", "description" => "Run the tests"}
            }
          ]
        }
      },
      %{
        "type" => "user",
        "message" => %{"content" => [%{"type" => "tool_result", "content" => "13 passed"}]}
      },
      %{"type" => "api-request", "params" => %{"system" => "raw system prompt"}}
    ]

    markdown = SessionLog.to_markdown(entries, redact)

    assert markdown =~ "**User:** Plan it"
    assert markdown =~ "**Claude:** Here is the plan."
    assert markdown =~ "`Bash` — Run the tests"
    assert markdown =~ "> result: 13 passed"

    for hidden <- ["secret context", "private reasoning", "raw system prompt"] do
      refute markdown =~ hidden
    end
  end
end
