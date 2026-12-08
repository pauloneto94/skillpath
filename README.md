# Skillpath

Learning paths toward a goal (a role, a project or a new stack), built on a skill graph.

**Stack:** Elixir: Phoenix LiveView, Ecto and SQLite. Req calls the LLM.

Skillpath reads a person's skills, works out what a goal needs from the skill graph in `priv/skills.json`, and turns the difference into an ordered path. It tracks progress along that path and explains every change to it.

An optional agent (Claude) suggests skills from the goal's free text, coaches each step, and checks what was learned: **Prove it** asks a question written for the step and grades the answer, and only a pass completes the step. Every agent call goes through a circuit breaker (an OTP process) with a live health panel, and every result has a graph-based fallback that says so on screen.

### Highlights

- **Prove it:** progress is earned, not clicked. The agent writes a scenario question at the step's target level and grades the answer 0–100; thresholds in code decide pass, partial credit or not yet.
- **Agent health dock:** a circuit breaker opens after repeated failures, so the app answers from the graph at once instead of waiting on a failing API. In development you can inject a timeout, a 5xx, a rate limit or bad JSON and watch the fallback take over live.
- **Metro map:** the path drawn as a metro line, laid out in pure Elixir and rendered as SVG, no JS.

## Run it locally

Requirements: Elixir 1.18+ and Erlang/OTP 27+ (for example `brew install elixir`).

```bash
mix setup
mix phx.server
```

Then open <http://localhost:4000>. `mix setup` creates the SQLite database and loads four fictional demo people (`Skillpath.Demo`). To start over:

```bash
mix ecto.reset
```

### Agent feature (optional)

The app works fully without an LLM. To turn the agent on, export a key in your shell before you start the server:

```bash
export ANTHROPIC_API_KEY=...   # never commit this
```

| Variable | Default | What it does |
|---|---|---|
| `ANTHROPIC_API_KEY` | unset | Turns the agent on. The key is read only from the environment. |
| `LLM_MODEL` | `claude-opus-5-5` | Which Claude model to call. |
| `LLM_SIMULATE_FAILURE` | unset | `timeout`, `http_500`, `rate_limit` or `bad_json`: start with that fault injected, so every call fails that way. |
| `CHAOS_CONTROLS` | on in dev | `true` shows the fault-injection buttons in the agent health dock outside development. |

### Install it (PWA)

Skillpath is an installable web app. In Chrome or Edge, use the install icon in the address bar. On a phone, use "Add to Home Screen". To try it from a phone on the same network, start the server on all interfaces and open your machine's address:

```bash
PHX_IP=0.0.0.0 mix phx.server
```

Browsers only install from `localhost` or HTTPS, so a phone over the local network may only offer a shortcut. Without a connection, the installed app shows an offline page; it never shows stale data. The icons are drawn by `mix skillpath.icons`.

## What you can do on screen

Open a person from the list. The page has three tabs: **Journey** (the next step, the map and the rest of the path), **My skills** and **Goal**.

1. **Skill profile:** skills with a level (1 Beginner to 5 Expert) and years, plus experience and headline. You can add a skill, remove it or change its level.
2. **Goal and gap analysis:** a goal is a role, a project or a stack, written as free text.
   - The gap starts from the graph: roles from a small catalog (`priv/roles.json`), skills named in the text, and their graph prerequisites.
   - You can add skills to the gap or remove them, and your edits survive later recalculations.
3. **Learning path:** the gap is ordered foundations first, then quick wins, and drawn as a metro map with the goal as the last stop. Each step shows what it unlocks and what it builds on (knowing Vue.js makes React.js a smaller step).
4. **Progress:** **Prove it** on a step asks a question; a passing answer raises the skill in the profile and the next step becomes active. A partial answer raises it one level and keeps the step open. Every check is stored with its score and who graded it (the AI or the graph). "Mark as done" is still there, behind a confirmation.
   - Changing the goal, the gap or the profile re-plans the path. Done steps are kept, or marked "not needed now".
   - The **Path history** panel explains each change: what was added, removed, done, retired or reordered, and why.
5. **Agent feature:** after a goal is saved, the AI suggests skills in the background, and "Coach me" on a step writes a short lesson: key ideas with examples (code for programming skills), a walkthrough, common mistakes and a practice task. The lesson is saved, so "Open lesson" brings it back at once, and "New lesson" asks for another. A badge always says where a result came from:
   - **AI suggestion / AI guidance:** the agent answered, and its skill ids were checked against the graph.
   - **AI unavailable — graph-based result:** the call failed or the answer could not be trusted. The badge gives the reason and a **Retry with AI** button.
6. **Agent health:** the dock in the bottom corner shows the circuit breaker (closed, open, half-open), the recent agent calls with how each ended and how long it took, and in development buttons to inject faults.

## How it is built

| Module | Role |
|---|---|
| `Skillpath.Graph` | The skill graph in memory (`:persistent_term`). Pure functions: ancestors, siblings, search, mentions in text. |
| `Skillpath.Profiles` | People and their skills. |
| `Skillpath.Goals` | Goals and the skills they require, each with a source (catalog, text, agent or manual) and an exclusion flag. |
| `Skillpath.Paths` | Gap, path, progress and revisions. Planning is pure, in `Skillpath.Paths.Planner`. |
| `Skillpath.Coach` | The agent feature. It always returns `{:ok, value, :agent}` or `{:ok, value, {:fallback, reason}}`. |
| `Skillpath.LLM` | Behaviour for the model. Adapters: `LLM.Anthropic` (Req, structured outputs) and `LLM.Fake` (tests). |
| `Skillpath.LLM.Guard` | Supervised GenServer around every call: the circuit breaker (pure, in `LLM.Breaker`), fault injection and a call log, broadcast on PubSub. |
| `Skillpath.Paths.MapLayout` | Pure geometry for the metro map. |
| `SkillpathWeb.UserLive` | The person's page. Agent calls run with `start_async`, so the page never waits on the LLM. |

### When the LLM fails

| Failure | What happens |
|---|---|
| No key | The graph result is shown, with "No API key is set". |
| Timeout | No retry. The graph result is shown. |
| 429, 5xx, 529, dropped connection | One retry (it honours a short `retry-after`), then the graph result. |
| Other 4xx | No retry. The graph result is shown. |
| Refusal, cut-off or empty answer | The graph result is shown. |
| Invalid JSON, missing fields | The graph result is shown. |
| Skill ids that are not in the graph | They are dropped. If none are left, the graph result is shown. |
| Exception in the adapter or the task | The graph result is shown. |
| Three service failures in a row | The circuit breaker opens: for 20 s calls skip the API and the graph answers at once. Then one probe call decides whether it closes. |

Design decisions and their trade-offs are logged in [`.worklog/README.md`](.worklog/README.md).

## Tests and checks

```bash
mix precommit   # compile with warnings as errors, format, credo --strict, tests
```

The HTTP failure cases are tested against `Req.Test` stubs, and the validation and fallback logic against the fake adapter. No test calls the real API.
