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
| Extensions built, if any | Installable PWA (D8); circuit breaker with live health panel and fault injection (D10) |

## Decisions

### D1. Build in Elixir rather than Rust
- **When:** day 1
- **Area:** architecture
- **Context:** my distance is "far", so the allowed stacks are Rust and Elixir. Neither was installed and I know neither well. Under two days remain.
- **Options considered:** Rust (Axum + SQLx + templates or a separate front end); Elixir (Phoenix LiveView).
- **Choice:** Elixir.
- **Why:** handling LLM failures is part of the score, and OTP gives that idiomatically (supervised tasks, timeouts, tagged tuples). LiveView gives a reactive UI for the demo without a separate front end. Short compile times fit the deadline. Trade-off: a dynamic language, so tests have to carry more of the correctness load.
- **Agent's role:** I asked the agent to read the challenge and compare both stacks for this task; it recommended Elixir and I agreed.
- **Commits:** `cafb348`
- **Looking back:** The choice held up: tagged tuples and OTP made every failure path explicit instead of hidden in exceptions. The hard part was not the syntax but the idioms; a late review still found `{:ok, _} =` matches and raises inside transactions that I now write as `with` and tagged errors from the start.
### D2. Phoenix LiveView with SQLite, one app, no separate API
- **When:** day 1
- **Area:** architecture, data
- **Context:** the five capabilities must be shown on screen, and the README must explain how to run the service locally.
- **Options considered:** JSON API plus a CLI; JSON API plus a JS front end; Phoenix LiveView server-rendered UI. For storage: PostgreSQL; SQLite.
- **Choice:** LiveView UI on SQLite (`ecto_sqlite3`), generated with `mix phx.new --database sqlite3`.
- **Why:** LiveView keeps all code in Elixir and makes progress changes visible live. SQLite means no database server to install, so a judge can run it with `mix setup && mix phx.server`. Trade-off: no concurrent-writer story, which a single-user demo does not need.
- **Agent's role:** the agent proposed the stack in a written plan (`docs/PLAN.md`); I reviewed and approved it before any code.
- **Commits:** `cafb348`
- **Looking back:** One app and no database server kept setup to two commands. Live code reloading surprised me once: after a struct changed, the graph kept in `:persistent_term` still had the old shape until I restarted the server.
### D3. Keep the skill graph in memory, not in a database table
- **When:** day 1
- **Area:** data, architecture
- **Context:** gap analysis and path ordering walk the graph (ancestors, siblings) on every recalculation. The graph is read-only and has 100 nodes.
- **Options considered:** a `skills` table with Ecto queries (recursive CTEs for ancestors); an in-memory struct loaded from `priv/skills.json` at startup.
- **Choice:** a `Skillpath.Graph` struct with pure functions, loaded once into `:persistent_term`. Database rows store only skill ids. A parent counts as a prerequisite of its children.
- **Why:** pure functions are trivial to test with small hand-built graphs, and lookups cost nothing. `:persistent_term` fits data that is written once and read everywhere. Trade-off: no foreign keys from user data to skills, so ids are validated in changesets instead. The file lists some children before their parents and treats them fine; an unknown parent makes the skill a root.
- **Agent's role:** the agent wrote the module and tests; I checked the edge cases it found in the real file (Jira before Project Management).
- **Commits:** `61a53d1`
- **Looking back:** Pure functions over the graph were the easiest code to test. The cost showed in use: a goal naming Elixir or Vercel found nothing, because neither is in `skills.json` and the agent is not allowed to add skills. Next time I would record unknown skills and flag them instead of dropping them.
### D4. Derive the gap from the graph, and keep the person's edits separate from suggestions
- **When:** day 1
- **Area:** data, domain logic
- **Context:** the gap must start from the skill graph, and the person must be able to add and remove skills. A goal can be a role, a project or a stack, written as free text, and it changes over time.
- **Options considered:** store the computed gap as rows; store only requirements and compute the gap on every read. For edits: overwrite suggestions in place; keep a `source` per requirement and an `excluded` flag.
- **Choice:** `goal_skills` stores requirements with a `source` (catalog, text, agent, manual) and an `excluded` flag. The gap is computed on read by the pure `Planner.gap/4`: unmet targets pull in their graph ancestors as prerequisites at Basic (2); a skill is missing while the current level is below the required one. Graph-only suggestions come from a small role catalog (`priv/roles.json`) plus skills named in the text.
- **Why:** recalculating suggestions only replaces derived rows, so manual additions and removals survive a goal change. A computed gap can never go stale when the profile changes. Removing a prerequisite stores an excluded row of its own, and the walk continues past it (removing Node.js still keeps JavaScript). Trade-off: prerequisite level is a fixed rule, not per edge, because the graph has no edge weights.
- **Agent's role:** the agent proposed the source/excluded model and the planner rules; I kept system fields (`source`, `excluded`) out of `cast` so a form cannot forge them.
- **Commits:** `79f8252`
- **Looking back:** Keeping the person's edits apart from suggestions worked: changing the goal never lost a manual choice. What I missed was that the goal's kind only reached the prompt; the form looked as if it changed something until the title ideas followed the kind.
### D5. Order the path topologically, foundations first, then quick wins
- **When:** day 1
- **Area:** domain logic
- **Context:** the missing skills must become an ordered path. The graph only says which skill depends on which; it has no notion of cost.
- **Options considered:** sort by graph depth; a plain topological sort; a topological sort with a priority among the skills that are ready at each point.
- **Choice:** Kahn's algorithm over the gap, picking among ready skills by (1) how many later steps it unlocks, (2) effort, (3) name. Effort is the level jump, minus one when the person already knows a sibling skill (Vue.js makes React.js cheaper). Each step says what it unlocks and what it builds on.
- **Why:** depth alone would put every root before any child, even unrelated ones. Unlock count puts shared foundations (JavaScript) first, and effort puts quick wins next, which keeps momentum. The name tie-break makes the order deterministic, so the agent can be compared against it and tests can pin it. Trade-off: effort is a coarse small/medium/large guess, not hours. Update (day 3): property tests (StreamData, test-only) now check on generated forests, profiles and goals that every prerequisite comes before the skills that need it, that every unmet target is in the path once, and that the graph grade never passes a step.
- **Agent's role:** the agent wrote the planner and tests; I checked the order on a realistic full-stack goal in the browser.
- **Commits:** `939e2fa`
- **Looking back:** A deterministic order made the planner easy to pin in tests. The property tests I added on the last day, which check that prerequisites always come first on generated graphs, are the ones I should have written on day one.
### D6. A step is done when the profile says so; path changes keep done steps and are logged
- **When:** day 1
- **Area:** domain logic, data
- **Context:** progress must say when a step is done, what comes next, and what happens when the path changes (new goal, edited gap, updated profile).
- **Options considered:** a done flag set only by a button; done derived from the profile level. For changes: rebuild the path from scratch; diff the stored path against a fresh plan and keep history.
- **Choice:** a step is done when the profile reaches its target level. "Mark as done" raises the level and syncs, and editing the profile has the same effect. `Paths.sync/3` re-plans, replaces open steps, keeps done steps, retires done steps the new goal no longer needs (and brings them back if needed again), reopens a done step when a higher level is now required, and stores a revision with its cause and the diff (added, removed, completed, retired, kept, reordered).
- **Why:** one source of truth (the profile) means the path and the gap can never disagree. Keeping done work visible after a goal change answers "what happens to my progress?" directly. Revisions make every change explainable on screen. Trade-off: "Mark as done" is self-reported; there is no assessment.
- **Agent's role:** the agent designed the sync and wrote the tests. Two bugs were caught by the tests before the UI: steps being deleted before their status update, and `change/2` seeing no change because fields were set on the struct first.
- **Commits:** `89ee8b9`
- **Looking back:** Making the profile the single source of truth meant the gap and the path never disagreed, and the revision log answered "what happened to my progress?". "Mark as done" is still self-reported; "Prove it" (D9) is the real answer to that.
### D7. The agent proposes, the graph checks, and every call has a graph fallback
- **When:** day 2
- **Area:** agent feature, error handling
- **Context:** the agent feature is judged on how it behaves when the LLM fails. It must never block the page or leave a feature without a result.
- **Options considered:** call the API inline in the LiveView; a GenServer queue; `start_async` with a context that always returns a result. For output: free text parsed with regexes; forced tool use; structured outputs (`output_config.format`).
- **Choice:** a `Skillpath.LLM` behaviour (`Anthropic` over Req, `Fake` for tests) and a `Skillpath.Coach` context whose functions always return `{:ok, value, :agent}` or `{:ok, value, {:fallback, reason}}`. Two uses: goal text to skills (ids constrained to the graph by a JSON-schema `enum`, then validated again; graph suggestions the agent did not mention are kept) and per-step guidance. The page shows the graph result at once and the agent's answer when `handle_async` gets it, with a badge (AI suggestion / AI unavailable — graph-based result, with the reason) and a retry button. One retry for 429/5xx/529 and dropped connections, none for timeouts. `LLM_SIMULATE_FAILURE` forces a failure for demos. Model from `LLM_MODEL` (default `claude-opus-5-5`), key only from `ANTHROPIC_API_KEY`; server-side refusal fallback enabled.
- **Why:** the graph is already a complete answer, so the LLM can only improve it; a bad answer degrades to what the app does anyway. Failure reasons are a small fixed set, so the UI can explain each one. Guidance is kept in the LiveView, not stored, because open steps are rebuilt on every sync. Trade-off: agent suggestions are re-applied as a whole, so a failed retry replaces earlier AI suggestions with the graph result (the badge stays truthful).
- **Agent's role:** the agent designed the contract and wrote the code and tests (Req.Test for HTTP failures, the fake adapter for validation). The default model moved from the plan's Sonnet to Opus 5.5, the current recommended model.
- **Commits:** `e494fca`
- **Looking back:** The most valuable decision: every agent feature has a working answer without the agent. Two things only showed up when I used the app myself: the agent reshaped the path a few seconds after saving without a word, and a goal with no matching skills said "Goal reached". A result from the fallback, or an empty result, has to be told apart from success on screen.
### D8. Ship the app as an installable PWA, not a native app
- **When:** day 2
- **Area:** delivery, UI
- **Context:** the app should be usable on a phone and installable, but the assigned stack is Elixir: a Swift, Kotlin, React Native or Flutter client would leave it.
- **Options considered:** a native or cross-platform client over a JSON API; a responsive site only; a PWA (manifest, service worker, icons) on top of the LiveView app.
- **Choice:** a PWA. `manifest.webmanifest` and `sw.js` are served from the root (scope `/`). The service worker fetches static files network-first and keeps a copy, and answers page requests without a connection with a short offline page; it never caches LiveView pages or data. Icons are drawn by `mix skillpath.icons` in pure Elixir (signed distance functions, PNG written by hand), so no image tool or design asset is needed. On phones and touch screens every control is at least 44px tall. LiveView's own "Attempting to reconnect" banner covers a dropped connection.
- **Why:** it keeps all logic in Elixir and adds one small JS file the browser requires. Network-first keeps dev live reload and new deploys correct; caching LiveView HTML would show stale data with a dead socket. Trade-off: no offline use of the app itself, only an honest offline page.
- **Agent's role:** the agent wrote the files and tests and checked the page at 375px (no horizontal scroll, tap sizes). That check also found that `<.button class=...>` dropped the `btn` classes, which left three full-width buttons unstyled; fixed in the same commit. Installation and the offline page were checked in desktop Chrome.
- **Commits:** `c5124e1`
- **Looking back:** Cheap to add and it works, but it matters little for the demo. I would spend that time on the agent's feedback in the UI first.
### D9. "Prove it": the agent checks a step before it counts as done
- **When:** day 2
- **Area:** agent feature, domain logic
- **Context:** "Mark as done" was self-reported, and the agent only summarised steps. Progress should mean something, and the agent should do work the graph cannot.
- **Options considered:** keep self-reporting; a fixed quiz bank per skill; an agent-written question graded by the agent, with a graph fallback.
- **Choice:** "Prove it" on each open step. The agent writes one scenario question at the target level, with hidden key points; the person answers in their own words; the agent grades 0–100. The outcome comes from the score by fixed thresholds in code (70 pass, 40 partial), never from the model. A pass completes the step (revision `step_proven`); a partial pass raises the level by one and keeps the step open (`partial_credit`); a fail changes nothing. Each check is stored with its score and who graded it. Without the agent, the graph writes the question from the skill and its sub-skills, and grades by key-point coverage, labelled as such. "Mark as done" stays, behind a confirmation.
- **Why:** a hand-written quiz bank for every skill and level is not possible in two days, and graph-only questions are generic; the agent makes the check specific. Thresholds in code keep the agent from passing a weak answer. The answer is untrusted input, so it is sent as tagged data and the prompt says to score attempts to steer the grade as 0. Trade-off: the graph grade checks coverage, not correctness, and says so on screen. Update after a code review on day 2: an answer stuffed with the key-point words could pass on the graph and raise a level, so the graph grade is now capped below a pass (partial credit at most; only the AI can pass a step), and `<answer>` tags inside the answer are stripped so it cannot close the data block.
- **Agent's role:** the agent designed the flow and wrote it with tests (thresholds, prompt injection, each outcome, the full UI flow with and without the AI). A test caught that partial credit changed a level but left no history entry, since the list of steps did not change; partial credit now always records a revision.
- **Commits:** `495ffa0`
- **Looking back:** A code review found that, without the agent, the graph's grade could pass a step on keyword stuffing. The lesson: the fallback can be useful, but it must never be able to do what only the agent should, so the graph now gives partial credit at most.
### D10. A circuit breaker around the agent, with a live health panel and fault injection
- **When:** day 2
- **Area:** agent feature, architecture
- **Context:** every feature already fell back to the graph when a call failed, but each call still waited for its own failure. With the API down, every click paid a full timeout. The fallback was also invisible unless it happened.
- **Options considered:** a timeout per call only; a breaker library; a small breaker of our own, as a pure state machine held by a supervised GenServer.
- **Choice:** `LLM.Breaker` is pure (closed, open, half-open; time passed in). `LLM.Guard` is a GenServer that holds it, the fault-injection setting and a short call log, and broadcasts each change on PubSub. `LLM.complete/2` asks the guard before a call and reports after; the call itself runs in the caller, so the guard never waits on the network. Three service failures in a row (timeout, 5xx, rate limit, network, crash) open the breaker for 20 s; then one probe decides. A bad answer resets the count (the service is up); a missing key is ignored. The person page has a dock showing the state, the calls and how each ended; in development (or with `CHAOS_CONTROLS=true`) it can inject a fault.
- **Why:** this is the part OTP is for, and it is small enough to own: about 100 lines, every transition unit-tested without timers. Measured in the browser with an injected timeout: three calls took 1.5 s each, the fourth fell back in 0.1 s. If the guard process is down, calls go out unguarded, so the guard can never take the agent down with it. Trade-off: one breaker for the whole node, not per person; with several nodes each keeps its own. Update (day 3): every call is also a `:telemetry` span (`[:skillpath, :llm, :call]`) tagged with the feature, the outcome and the failure reason, so LiveDashboard shows the agent's latency and failures next to the dock.
- **Agent's role:** the agent proposed it as a way to make the fallback visible, and wrote it with tests. Tests skip the global guard (`llm_guard: nil`) so async tests cannot open a breaker for each other; guard tests start their own.
- **Commits:** `801cc10`
- **Looking back:** The part where I learned the most OTP. Fault injection made the failure story something I can show, not just claim. I added `:telemetry` events only at the end; next time I would emit them from the first call and build the dock on top of them.
### D11. Draw the path as a metro map, laid out in pure Elixir
- **When:** day 2
- **Area:** UI
- **Context:** the path was a long list. It did not show at a glance how far along the person is or what comes next.
- **Options considered:** a JS graph library (vis.js, D3); a Mermaid diagram; an SVG laid out on the server.
- **Choice:** `Paths.MapLayout` places the steps as stations on a line that winds row by row, with the goal as the last stop, and returns plain geometry. A function component draws it as SVG: done stations filled, the next one pulsing, the track flowing into it. Seven stations per row on wide screens, two on phones. Each station links to its step.
- **Why:** no JS, no new dependency, and the layout is a pure function with tests. The map is re-rendered by LiveView like any other markup, so it moves when a step is proven. Trade-off: it shows order, not the graph's branches (which skill unlocks which); that stays in the step cards.
- **Agent's role:** the agent wrote the layout and component and checked both sizes in the browser.
- **Commits:** `3b34ad5`
- **Looking back:** The screen people notice first, and as a pure layout function it was easy to test. It shows order but not which skill unlocks which, and that still lives in the step cards.
### D12. Organise the person page around the journey, in tabs
- **When:** day 2
- **Area:** UI
- **Context:** the person page had grown to one 4,500 px scroll: profile forms first, the next step and "Prove it" at the very bottom, the same skills listed twice (gap and path), and three identical buttons on every step.
- **Options considered:** keep one page and reorder it; split it into tabs; separate pages per section.
- **Choice:** three tabs on one LiveView, kept in the URL (`?tab=skills`, `?tab=goal`): **Journey** (the next step as a large card with "Prove it" and "Coach me", the map, later steps as compact rows that open on click, done steps, history), **My skills** and **Goal** (goal and gap editing). A header shows the person, the goal and a progress ring. The people list shows each person's goal and progress.
- **Why:** the page should answer "what do I do now?" first, and editing is occasional. Tabs are hidden panels rather than separate renders, so streams keep their items and every element keeps its id; no test had to change. The row toggles use `JS` commands, which LiveView keeps across server updates. Trade-off: the gap and the path are no longer side by side.
- **Agent's role:** the agent reviewed the old page in the browser, proposed two layouts (the user chose tabs), built it and checked it at desktop and phone widths. On the phone the map moves below the steps so the next step stays near the top.
- **Commits:** `3939051`
- **Looking back:** Tabs made "what do I do now?" the first thing on the page. The catch was feedback that lived in one tab only: the agent's status was on the Goal tab while saving the goal took you to Journey. Status has to follow the person.
### D13. "Coach me" writes a lesson, not a summary
- **When:** day 2
- **Area:** agent feature
- **Context:** "Coach me" answered in two sentences and a few actions. Nobody could learn anything from it.
- **Options considered:** longer free text; links to outside material; a structured lesson.
- **Choice:** the agent writes a structured lesson: overview, what carries over from the person's skills, three to five key ideas each with an explanation and an example (runnable code for programming skills), a walkthrough, common mistakes, a practice task, next actions, free references by title, and when the step is done. A lesson without its core (overview, two key ideas, an exercise, a finish line) is rejected and the graph version is shown. Lessons get 8,000 output tokens and 90 s (`timeout_ms` on the request) instead of the 30 s default.
- **Why:** structure lets the page show code as code and keep every section in its place, and lets the app reject a thin answer. The first real call took 29 s, just under the old timeout, so the longer limit is needed. No links, because the model cannot check them. Trade-off: the lesson is not stored, so reopening it costs another call.
- **Agent's role:** the agent wrote the prompt, schema, validation and view, then ran one real call to check length, timing and rendering.
- **Commits:** `380f066`
- **Looking back:** The lesson became the most useful thing the agent produces. A 29 s first call taught me that timeouts belong to the request, not to the whole client.

### D14. Keep the coach's lessons, and write a new one only on request
- **When:** day 2
- **Area:** agent feature, data model
- **Context:** a lesson takes up to a minute and a paid call, and closing it threw it away (the trade-off in D13).
- **Options considered:** cache in memory for the session; store every lesson as history; store the latest agent lesson per step.
- **Choice:** a `step_lessons` table keeps the latest agent lesson per goal, skill and target level, in the agent's answer format. "Coach me" becomes "Open lesson" and opens it at once, with no call; "New lesson" asks the agent again and replaces it only if the agent answers. Graph lessons are not stored. A stored lesson is read back through the same validation as a fresh one, and a lesson for another target level is not offered.
- **Why:** the lesson is the slowest and most expensive thing in the app, and people come back to it while they learn. Keying it by target level means a raised target gets a fresh lesson. Trade-off: no history of earlier lessons.
- **Agent's role:** the agent proposed storing lessons after the D13 trade-off, and wrote the migration, the context functions, the view and the tests once the user agreed.
- **Commits:** `b20d384`
- **Looking back:** Storing the lesson removed the slowest and most expensive repeat in the app. No history of earlier lessons is a trade-off I would keep.

## Anything else

- **Known limitations:** "Mark as done" is still there, self-reported, behind a confirmation; "Prove it" is the checked way. Without the agent, the graph grades by coverage of key points, not correctness, so it gives partial credit at most. Effort per step is a small/medium/large guess. The circuit breaker is per node. There are no accounts: anyone with the URL can edit any person. The installed app has no offline mode beyond an offline page.
- **Next:** spaced re-checks of proven skills; a JSON API that mirrors the UI; effort estimates from the agent, checked against the graph.
- **Agent files:** `AGENTS.md` (with `CLAUDE.md` pointing to it), `.claude/launch.json`, and redacted session logs in `agent-logs/`, exported with `mix skillpath.session_log`.
- **History note:** before the first push, the first ten commits were rewritten once (`git filter-branch`) to replace a work e-mail with my personal one as author. Messages, `Decision:` trailers, dates and file contents are unchanged; only the hashes changed, and the hashes above are the new ones. Nothing else was rebased or squashed.
