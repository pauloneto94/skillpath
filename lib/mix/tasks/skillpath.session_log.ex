defmodule Mix.Tasks.Skillpath.SessionLog do
  @shortdoc "Turns a Claude Code session file into a redacted Markdown log"

  @moduledoc """
  Turns a Claude Code session file (JSON lines) into a Markdown transcript
  that can be shared:

      mix skillpath.session_log SESSION.jsonl agent-logs/session.md --name "Ada Lovelace"

  It keeps the user's messages, the agent's replies and a one-line summary
  of each tool call and result. It drops hidden reasoning, system
  reminders and metadata, and redacts:

    * e-mail addresses
    * home-directory and temp paths (they carry the account name)
    * the account name and every `--name` given (repeatable)
    * UUIDs (session, account and organization ids)
    * anything shaped like an API key or token, and Phoenix session tokens
  """

  use Mix.Task

  @result_limit 300
  @input_limit 300

  @impl Mix.Task
  def run(args) do
    {opts, paths} = OptionParser.parse!(args, strict: [name: :keep])

    case paths do
      [input, output] ->
        names = Keyword.get_values(opts, :name)

        markdown =
          input
          |> File.stream!()
          |> Stream.map(&JSON.decode!/1)
          |> to_markdown(redactor(names))

        File.mkdir_p!(Path.dirname(output))
        File.write!(output, markdown)
        Mix.shell().info("Wrote #{output}")

      _ ->
        Mix.raise("Usage: mix skillpath.session_log SESSION.jsonl OUTPUT.md [--name NAME]")
    end
  end

  @doc "Renders session entries as Markdown, passing all text through `redact`."
  @spec to_markdown(Enumerable.t(), (String.t() -> String.t())) :: String.t()
  def to_markdown(entries, redact) do
    body =
      entries
      |> Stream.flat_map(&render_entry/1)
      |> Stream.map(redact)
      |> Enum.join("\n\n")

    "# Claude Code session log\n\n" <>
      "Redacted export: paths, e-mails, names and ids removed; hidden reasoning, " <>
      "system reminders and long tool output left out.\n\n" <> body <> "\n"
  end

  @doc """
  A function that redacts private data from text. `names` are extra
  strings to hide, such as the developer's name.
  """
  @spec redactor([String.t()]) :: (String.t() -> String.t())
  def redactor(names \\ []) do
    account = System.get_env("USER")

    # Longest first, so "Ada Lovelace" goes before "Ada".
    name_rules =
      for name <- Enum.sort_by(names ++ List.wrap(account), &(-String.length(&1))),
          name != "" do
        {Regex.compile!(Regex.escape(name), "i"), "<user>"}
      end

    rules =
      [
        {~r/[\w.+-]+@[\w-]+(\.[\w-]+)+/, "<email>"},
        {~r{(/private)?/tmp/claude-\d+\S*}, "<tmp>"},
        {~r{/Users/[^/\s"']+}, "~"},
        {~r{/home/[^/\s"']+}, "~"},
        {~r/(?<![0-9a-f])[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(?![0-9a-f])/i,
         "<id>"},
        {~r/\bsk-ant-[\w-]+/, "<api-key>"},
        {~r/\b(gh[pousr]_|xox[baprs]-)[\w-]{10,}/, "<token>"},
        {~r/(API_KEY|TOKEN|SECRET)=(?!\.\.\.)[^\s"'`]+/, "\\1=<redacted>"},
        # Session tokens in Phoenix's debug logs, raw or HTML-escaped.
        {~r/(_csrf_token"\s*(?:=>|=&gt;)\s*")(?!\[FILTERED\])[^"]+/, "\\1<redacted>"}
      ] ++ name_rules

    fn text ->
      Enum.reduce(rules, text, fn {regex, replacement}, acc ->
        Regex.replace(regex, acc, replacement)
      end)
    end
  end

  defp render_entry(%{"type" => "user", "message" => %{"content" => content}}) do
    content
    |> blocks()
    |> Enum.flat_map(fn
      %{"type" => "text", "text" => text} ->
        user_text(text)

      %{"type" => "image"} ->
        ["**User:** [image]"]

      %{"type" => "tool_result"} = block ->
        ["> result: " <> short(result_text(block), @result_limit)]

      _ ->
        []
    end)
  end

  defp render_entry(%{"type" => "assistant", "message" => %{"content" => content}}) do
    content
    |> blocks()
    |> Enum.flat_map(fn
      %{"type" => "text", "text" => text} ->
        if blank?(text), do: [], else: ["**Claude:** " <> text]

      %{"type" => "tool_use", "name" => name, "input" => input} ->
        ["`#{name}` " <> tool_input(input)]

      _ ->
        []
    end)
  end

  defp render_entry(_other), do: []

  defp blocks(text) when is_binary(text), do: [%{"type" => "text", "text" => text}]
  defp blocks(list) when is_list(list), do: list

  defp user_text(text) do
    text =
      text
      |> String.replace(~r{<system-reminder>.*?</system-reminder>}s, "")
      |> String.replace(~r{<(local-command|command)-[a-z]+>.*?</\1-[a-z]+>}s, "")
      |> String.trim()

    if text == "", do: [], else: ["---\n\n**User:** " <> text]
  end

  # Shell commands show their description and the command itself; other
  # tools show their most telling argument.
  defp tool_input(%{"command" => command} = input) when is_binary(command) do
    "— #{short(input["description"] || "", @input_limit)}\n\n```\n#{short(command, @input_limit)}\n```"
  end

  defp tool_input(input) do
    summary =
      Enum.find_value(~w(description file_path url query prompt), &string_at(input, &1)) ||
        JSON.encode!(input)

    "— " <> short(summary, @input_limit)
  end

  defp string_at(map, key) do
    case map[key] do
      value when is_binary(value) -> value
      _ -> nil
    end
  end

  defp result_text(%{"content" => content}) when is_binary(content), do: content

  defp result_text(%{"content" => content}) when is_list(content) do
    Enum.map_join(content, " ", fn
      %{"type" => "text", "text" => text} -> text
      %{"type" => "image"} -> "[image]"
      _ -> ""
    end)
  end

  defp result_text(_block), do: ""

  defp short(text, limit) do
    text = text |> String.replace(~r/\s+/, " ") |> String.trim()
    if String.length(text) > limit, do: String.slice(text, 0, limit) <> " …", else: text
  end

  defp blank?(text), do: String.trim(text) == ""
end
