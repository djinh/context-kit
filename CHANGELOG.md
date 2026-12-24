# Changelog

## Unreleased

- `ck_state`: treat a pane as `busy` when tmux `#{pane_in_mode}` is non-zero (e.g. copy mode) or
  cannot be read, so keystrokes are not sent to tmux instead of the session.

- `ck_log`, `compact-boundary` and `compact-session`: when `compact.log` cannot be written, print
  one warning line on stderr and return 0 so a finished compaction still reports its own exit code.

- `ck_check_tmux`, `compact-sweep`, `ctx-watch`, `compact-session` and `compact-boundary`: verify
  that the first word of `CONTEXT_KIT_TMUX` exists before running, printing an error on stderr and
  exiting with a dedicated code (`2` in `compact-sweep`/`ctx-watch`, `5` in `compact-boundary`,
  `7` in `compact-session`); finding no sessions with a working tmux stays exit 0.

- `hooks/session-start.sh`: use `timeout`, else `gtimeout`, else run `CONTEXT_KIT_TRACKER_CMD`
  without a limit of its own; drop stderr so shell errors never enter agent context, and report a
  failed or timed-out tracker in one line after whatever it printed, with exit 0.

- `systemd/context-kit-sweep.service`: remove `-` from `ExecStopPost=ctx-watch` so a watchdog alert
  marks the oneshot unit failed (`systemctl --user --failed`, `OnFailure=`) while still running
  after a `compact-sweep` failure without clearing it.

- `session-run`: resolve `DIR` with `pwd -P` when locating the transcript file so symlinked working
  directories resume the existing session instead of starting anew.

- `compact-sweep`: treat empty, `0`, `false`, `no` and `off` (case-insensitively) as disabling
  `CONTEXT_KIT_DRY_RUN`, and any other value as enabling it.

- `hooks/common.sh`: accept any JSON whitespace (including tabs, CR and line breaks) around `:` in
  the no-`jq` fallback; document that nested keys of the same name are not supported.

- Lock files: store the owner's start time beside its PID on one line (clock ticks since boot on
  Linux, `ps -o lstart=` in UTC elsewhere), and take over a lock whose PID belongs to a different
  process; fall back to PID alone when the start time is absent or unreadable.

- `statusline.sh`: print `ctx ?` on empty input as well as non-JSON input.

- Tests: cover copy-mode and unreadable `pane_in_mode`, unwritable log dir in `compact-boundary`
  and `compact-sweep`, missing `tmux`, `session-start.sh` without `timeout` / with `gtimeout` /
  with a failing tracker, symlinked `DIR` in `session-run`, `CONTEXT_KIT_DRY_RUN` values, hooks
  without `jq` and multiline JSON, lock PID reuse and start-time checks, `compact-boundary` busy
  then idle / still compacting / missing ctx afterwards, `pre-compact.sh` with unwritable state
  dir, `compact-sweep` missing/below-minimum ctx, and `statusline.sh` non-JSON/empty/no-`jq`.

- `ck_pane` and `ck_ctx`: keep grey/dim text outside the prompt line so grey status lines
  (including split spans) are read again; read `ctx NN%` only below the last prompt line (or in
  the last 12 non-blank lines when no prompt is visible) and ignore values above 100.

- `ck_state`: check busy indicators in the full non-prompt text and check whether the prompt
  character itself is grey; strip dim or grey suggestions only behind the prompt character on the
  prompt line.

- `ck_state`: report `idle` only when nothing appears below the prompt except the optional
  input-box lower rule, the status line, and footer lines under it, treating permission questions,
  numbered choices, or unrecognised lines below an earlier empty prompt as `busy`.

- `compact-session` and `compact-boundary`: verify `idle` twice (`CONTEXT_KIT_CONFIRM_SLEEP`,
  default 1 s) before typing; re-read `before` on each `compact-boundary` retry (exiting 0 if
  already below `CONTEXT_KIT_MIN_CTX`) and require a strictly lower `ctx%` to confirm compaction
  (same or higher exits 4).

- One lock file per session (`CONTEXT_KIT_LOCK_DIR`, default
  `~/.local/state/context-kit/lock`) held by `compact-session` and across retries by
  `compact-boundary`, with race-free takeover of dead-PID locks, cleanup on exit and signals,
  exit 3 when locked, and refusal without typing if the lock directory cannot be created (exit 6
  in `compact-session`, exit 3 in `compact-boundary`).

- Tests: add captured-screen suite `tests/panes.sh` with fixtures under `tests/panes/` (run by
  `tests/run.sh`), plus fake-pane tests for rising `ctx%`, already-compacted retry, concurrent
  `compact-session`, stale-lock takeover, unwritable lock directory, and lock cleanup.

- Tests: pre-compact marker rewrite, compact-boundary exit 2 without a ctx reading and its generic keep-list fallback, and the 800-character keep-list limit (#37).

- `ck_sessions` discovers sockets in `CONTEXT_KIT_SOCKET_DIR` when set, for a `CONTEXT_KIT_TMUX`
  wrapper that runs tmux as another user (#14).

- `compact-boundary` retries only a busy session or typed text, stops at once on other
  `compact-session` errors (exit 3), and exits 4 instead of reporting success when the compaction
  isn't confirmed (#13).

- `lib.sh` and `compact-session`: add `ck_pane_id` to target a session's first-created pane
  rather than the active pane, and treat non-blank lines between the last prompt line and the
  bottom input-box rule (`─`) in `ck_state` as `typed`.

- `ck_sessions`, `compact-sweep` and `ctx-watch` handle session slugs containing spaces or glob
  characters without splitting or expanding them, and strip `CONTEXT_KIT_SOCKET_PREFIX` literally.

- `compact-session` sends control characters in keep instructions as spaces.

- `ck_state` treats regex metacharacters in `CONTEXT_KIT_PROMPT_CHAR` literally.

- `compact-session` sends newlines in keep instructions as spaces.

- `session-start` removes the compaction marker after reporting it.

- `compact-session` exits successfully after sending `/compact` even if it cannot write its log.

- `compact-sweep` exits nonzero when any compaction fails.

- `lib.sh` and `compact-session`: survive missing `ctx NN%` readings and blank or vanished panes
  under `set -euo pipefail`, use exact tmux session matching (`=session` / `=session:`) with a
  pane ID resolved once in `compact-session`, and classify idle vs. typed from the last prompt
  line rather than any earlier empty prompt.

- `session-run` no longer expands glob characters in `EXTRA_ARGS`.

- `session-run` rejects an empty `DIR` in the env file.

- `session-run` accepts uppercase UUIDs and rejects malformed session IDs.

- `-h` / `--help` on `compact-boundary`, `compact-session`, `compact-sweep`, `ctx-watch` and
  `session-run` prints the script's header comment and exits 0.

## 0.2.0

- Input-box check: also ignore Claude Code's grey prompt suggestion (ESC[38;5;240m ... ESC[39m),
  drawn by newer versions instead of dim text. Before, a session showing a suggestion counted as
  "typed" and was never compacted. A grey span that holds other escapes is kept (fail safe).
- Busy check: "Running N shell command" counts as a running turn.
- `lib.sh` moved from `bin/` to `lib/`, so the plugin no longer offers it as a command; the
  scripts find it through symlinks too.
- New `context-discipline` skill: the rules as a self-contained skill (notes-file template,
  routine after compaction), usable by any agent that reads SKILL.md files.
- New `tests/run.sh`: offline tests on fake tmux panes (no Claude Code, no login needed).
- README: quick start, install from GitHub, stable status line path, tests.

## 0.1.0

- Rules page for agents' CLAUDE.md (`rules/CONTEXT-RULES.md`).
- Claude Code plugin: SessionStart hook (reminds the agent to read its notes file, optional
  tracker step), PreCompact hook (logs the compaction, leaves a marker the next
  SessionStart shows), `coordinator` skill.
- Coordinator scripts: `compact-session`, `compact-boundary`, `compact-sweep`, `ctx-watch`,
  `statusline.sh`, `session-run`.
- Example systemd user units: session runner, sweep service and timer.
