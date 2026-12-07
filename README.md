# Skillpath

Learning paths toward a goal (a role, a project or a new stack), built on a skill graph.

**Stack:** Elixir — Phoenix LiveView, Ecto, SQLite.

## Run it locally

Requirements: Elixir 1.18+ and Erlang/OTP 27+ (for example `brew install elixir`).

```bash
mix setup
mix phx.server
```

Then open <http://localhost:4000>.

### Agent feature (optional)

The app works without an LLM. To turn the agent on, export a key in your shell before starting the server:

```bash
export ANTHROPIC_API_KEY=...   # never commit this
```

## Tests

```bash
mix precommit
```
