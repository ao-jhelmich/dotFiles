# Legacy `herdr` TUI reference

Only for the older terminal multiplexer `herdr` (checked against 0.9.5), not herdr-app. Use it only when the user explicitly works in the `herdr` TUI. Gate: `test "${HERDR_ENV:-}" = 1`; never control it from outside. Do not run bare `herdr` (opens the TUI).

## Cheat sheet

```bash
herdr workspace list
herdr workspace create --cwd PATH --label TEXT --no-focus
herdr pane split --current --direction right --cwd "$PWD" --no-focus   # new id in .result.pane.pane_id
herdr agent start <name> --kind claude --pane <id> -- --permission-mode auto --model haiku
herdr agent prompt <name> "<task>" --wait --timeout 120000
herdr agent read <name> --source recent-unwrapped --lines 120
herdr agent list
herdr pane run <id> "just test"
herdr pane read <id> --source recent-unwrapped --lines 120
```

`agent start` needs an existing shell pane and never creates layout. `agent prompt` rejects a `blocked` agent: inspect and ask the user. Never `herdr server stop`, never `workspace close --group` to get past an error, `--trust-repository` only after the user verified the repo.

## IDs and caller context

- workspace `w1`, tab `w1:t1`, pane `w1:p1`. Closed IDs are not reused.
- After `pane move`, use `.result.move_result.pane.pane_id` or the agent name. `.result.move_result.previous_pane_id` is only for the moved process's own caller context; never use it as a general target.
- Caller context injected into each pane: `$HERDR_WORKSPACE_ID`, `$HERDR_TAB_ID`, `$HERDR_PANE_ID`.
- Creation responses: `workspace create` → `.result.workspace`, `.result.tab`, `.result.root_pane`. `tab create` → `.result.tab`, `.result.root_pane`. `pane split` → `.result.pane`.
- Agent names: `[a-z][a-z0-9_-]{0,31}`, unique among live agents, cleared when the agent exits or is replaced.

## Agent states

- `idle`, `done`: ready for input. Seen state decides which one; reads do not mark seen, focus does.
- `working`: turn in progress.
- `blocked`: approval or question UI detected.
- `unknown`: present but unclassified. Does not prove completion.

`agent prompt --wait` waits for the first settled `idle`, `done`, or `blocked`. Standalone `agent wait` uses the same defaults. Use `--until <STATUS>` only for state-specific waits such as `--until blocked`. A prompt from a non-working state must show `working` or `blocked` within five seconds, or it returns `agent_prompt_stalled`.

`agent start` returns after the expected agent is detected and ready. If it is blocked at startup it returns `agent_not_ready` but keeps the name for `agent read` and `agent send-keys`. Default startup timeout is 30 seconds.

## Ordinary commands

`pane run` sends text plus Enter atomically. `pane wait-output` checks the current snapshot first, so old output can match. Use `--match` for a literal or `--regex` for a Rust regex. Omitting `--timeout` waits forever.

## Remote SSH machines

- Use the same `--machine` prefix for every command in a sequence: `herdr --machine <label-or-id> agent list`.
- The selector is an enabled saved profile ID or a unique case-sensitive label, not a hostname.
- Do not combine `--machine` with `--session` or `--remote`.
- Local IDs and `--current` do not identify remote panes. Discover remote IDs on that machine.
- Both installations need machine API forwarding, and the remote server must already run and be API-compatible. Forwarding never installs, starts or restarts a server and never falls back to local.
- Remote worktree paths: absolute, `~`, or `~/...`. Plugin link paths: absolute.
- A connection failure does not prove the mutation was not applied. Inspect remote state before retrying.
- `herdr machine list` shows saved profiles, not a cross-machine pane inventory. Add/remove/enable/disable profiles only when asked. Removing a profile does not stop remote sessions.
- `machine status [<label-or-id>] --json` diagnoses a failing machine.
- `machine reconnect` needs the user to complete SSH auth in their own terminal. Do not run it for them.
- Setup asks before stopping an incompatible remote server; default is No. Do not approve replacement without the user's consent.
