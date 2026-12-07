# Work log

Record the decisions that shaped your solution, and why you made them. Pick real choices you had to weigh, not every small step. Judges and reviewers read this alongside your code, demo and agent files.

Keep it short: a few lines per field is enough. Don't put your name or other personal details in this file.

## Linking decisions to your git history

Every decision must be traceable in your commits. Follow these three rules:

1. **Give each decision an ID**: `D1`, `D2`, `D3`, and so on, in the order you make them.
2. **Log it when you make it.** Add the entry to this file in the same commit as the first code that carries the decision out, or in an earlier commit. Don't write the log at the end.
3. **Tag every commit that carries the decision out** with a trailer on the last line of the commit message:

   ```
   Add retry wrapper for outbound HTTP calls

   Decision: D4
   ```

   A commit that carries out more than one decision gets one trailer line per decision.

Don't squash, rebase or force-push your history, because that removes the link between this log and your code.

Check your links before you submit:

```
git log --grep="Decision: D4" --oneline
git log --oneline -- .worklog/README.md
```

The first command should list the commits for that decision. The second should show this file growing over the five days, not appearing in one commit at the end.

## About your build

| | |
|---|---|
| Stack you built in | Elixir (Phoenix LiveView, Ecto, SQLite) |
| Interface (API, CLI, UI, other) | UI (Phoenix LiveView) |
| Coding agent(s) and model(s) | Claude Code (Fable 5.2 for planning, Opus 5.5 for building) |
| LLM used in the agent feature | Claude via the Anthropic Messages API (model set by `LLM_MODEL`) |
| Extensions built, if any | Planned: installable PWA |

## Decisions

### D1. Build in Elixir rather than Rust

- **When:** day 1
- **Area:** architecture
- **Context:** my distance is "far", so the allowed stacks are Rust and Elixir. Neither was installed and I know neither well. Under two days remain.
- **Options considered:** Rust (Axum + SQLx + templates or a separate front end); Elixir (Phoenix LiveView).
- **Choice:** Elixir.
- **Why:** handling LLM failures is part of the score, and OTP gives that idiomatically (supervised tasks, timeouts, tagged tuples). LiveView gives a reactive UI for the demo without a separate front end. Short compile times fit the deadline. Trade-off: a dynamic language, so tests have to carry more of the correctness load.
- **Agent's role:** I asked the agent to read the challenge and compare both stacks for this task; it recommended Elixir and I agreed.
- **Commits:**
- **Looking back:**

### D2. Phoenix LiveView with SQLite, one app, no separate API

- **When:** day 1
- **Area:** architecture, data
- **Context:** the five capabilities must be shown on screen, and the README must explain how to run the service locally.
- **Options considered:** JSON API plus a CLI; JSON API plus a JS front end; Phoenix LiveView server-rendered UI. For storage: PostgreSQL; SQLite.
- **Choice:** LiveView UI on SQLite (`ecto_sqlite3`), generated with `mix phx.new --database sqlite3`.
- **Why:** LiveView keeps all code in Elixir and makes progress changes visible live. SQLite means no database server to install, so a judge can run it with `mix setup && mix phx.server`. Trade-off: no concurrent-writer story, which a single-user demo does not need.
- **Agent's role:** the agent proposed the stack in a written plan (`docs/PLAN.md`); I reviewed and approved it before any code.
- **Commits:**
- **Looking back:**

## Anything else

Optional: known limitations, shortcuts you took because of the five-day window, or what you'd build next.
