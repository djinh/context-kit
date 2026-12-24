# context-kit

Context-window discipline for a swarm of long-lived Claude Code sessions.

## The problem

A Claude Code session that runs for days fills its context window. Claude Code then
compacts it, often while the session is idle, without warning and without asking what to keep.
Whatever the agent knew but never wrote down is gone. With many agents this happens every day.

## The method

1. **Every agent keeps a notes file** (standing rules, current state, open items, decisions
   made with the human) and updates it at each clean point.
2. **After any compaction or restart, the agent reads the notes file first.** A hook
   reminds it. A task tracker is an optional second step.
3. **One coordinator session compacts the others at clean points,** before the automatic
   compaction lands at a bad moment, with a keep-list it chose.
4. **Big jobs are split into small, well-briefed pieces** so that each worker's context stays small.

```mermaid
flowchart LR
  subgraph worker["each worker (tmux socket cs-SLUG, systemd unit)"]
    A[Claude Code] -->|status line| S["ctx NN%"]
    A <-->|read first, update at clean points| N[(NOTES.md)]
  end
  S -. capture-pane .-> W[ctx-watch: report >= 70%]
  S -. capture-pane .-> B[compact-boundary]
  T[systemd timer, every 2 h] --> SW[compact-sweep]
  SW -->|idle and >= 20%| B
  B -->|"/compact keep-list, only if idle and input box empty"| A
  A -->|PreCompact hook| L[(log + marker)]
  L -->|SessionStart hook: read NOTES.md first| A
```

## Quick start

- **One agent:** install the plugin (below) and paste `rules/CONTEXT-RULES.md` into its CLAUDE.md.
  After every compaction or restart the agent is told to read its notes file first.
- **Many agents:** do the same in every session, run each session in its own tmux socket, give
  them the status line, and let one coordinator session run `compact-sweep` and `ctx-watch`
  (or the systemd timer).

## What is in the box

| Part | Path | Purpose |
|------|------|---------|
| Rules | `rules/CONTEXT-RULES.md` | One page for each agent's CLAUDE.md |
| Hooks | `hooks/` | SessionStart reminder, PreCompact record |
| Discipline skill | `skills/context-discipline/SKILL.md` | The rules as a skill, for any agent (works without the scripts) |
| Coordinator skill | `skills/coordinator/SKILL.md` | For the coordinator session only |
| Scripts | `bin/` (helpers in `lib/`) | `compact-session`, `compact-boundary`, `compact-sweep`, `ctx-watch`, `statusline.sh`, `session-run` |
| systemd examples | `systemd/` | Session unit, sweep service and timer |
| Tests | `tests/run.sh` | Offline tests on fake tmux panes |

Needs: bash, tmux, jq, GNU sed/grep/readlink (and `timeout` or GNU coreutils `gtimeout` for the `CONTEXT_KIT_TRACKER_CMD` time limit). systemd is optional (cron or a loop works too).

## Install

### As a Claude Code plugin

In each agent session (hooks) and in the coordinator (skill too):

```
/plugin marketplace add djinh/context-kit
/plugin install context-kit@context-kit
```

or from a local clone: `/plugin marketplace add /path/to/context-kit`. The same from a shell:
`claude plugin marketplace add djinh/context-kit && claude plugin install context-kit@context-kit`.
To try it for one run without installing: `claude --plugin-dir /path/to/context-kit`.

The plugin provides the hooks and the skills. The scripts in `bin/` still need the
status line and, for the coordinator, the environment (below).

### Without the plugin

1. Paste `rules/CONTEXT-RULES.md` into each agent's CLAUDE.md.
2. Add the hooks to `~/.claude/settings.json` (or a project's `.claude/settings.json`), using the same
   shape as `hooks/hooks.json` but with absolute script paths:
   ```json
   { "hooks": {
       "SessionStart": [{ "matcher": "startup|resume|clear|compact",
         "hooks": [{ "type": "command", "command": "/path/to/context-kit/hooks/session-start.sh" }] }],
       "PreCompact": [{ "hooks": [{ "type": "command", "command": "/path/to/context-kit/hooks/pre-compact.sh" }] }]
   } }
   ```
3. Copy `skills/context-discipline/` to each agent's `~/.claude/skills/`, and `skills/coordinator/`
   to the coordinator's (both optional; the second is a reference page for the coordinator).

### Status line (both ways)

The scripts read `ctx NN%` from the pane, so every session needs a status line that prints it:

```json
{ "statusLine": { "type": "command", "command": "/path/to/context-kit/bin/statusline.sh" } }
```

It prints `<model> | <dir> | ctx 42%`. If you already have a status line, just include `ctx NN%`.
Point it at a stable path (your clone, or a copy in `~/.claude/`), not at the plugin cache: the
installed plugin lives under a versioned directory that changes with every update.
(`used_percentage` is as Claude Code defines it for the status line input.)

### Running sessions under systemd + tmux (optional)

```
cp systemd/*.service systemd/*.timer ~/.config/systemd/user/     # adjust the paths inside
mkdir -p ~/.config/context-kit/sessions && cp examples/session.env ~/.config/context-kit/sessions/worker-1.env
systemctl --user daemon-reload
systemctl --user enable --now claude-session@worker-1            # tmux -L cs-worker-1 attach -t main
systemctl --user enable --now context-kit-sweep.timer           # coordinator host
```

Sessions you start another way work too, as long as each is in its own tmux socket named
`<prefix><slug>` with a session called `main`.

In `context-kit-sweep.service`, `ctx-watch` runs in `ExecStopPost=` without `-`. That way
`ctx-watch` still runs when `compact-sweep` fails, and a non-zero exit from either `compact-sweep`
or `ctx-watch` (exit 1 when a session is at or above `CONTEXT_KIT_WARN_CTX`) marks the oneshot unit
failed (visible in `systemctl --user --failed` and triggering `OnFailure=`), without losing a
sweep failure when `ctx-watch` exits 0.

## Configuration

All optional. Scripts read the `CONTEXT_KIT_*` variables from their environment; the hooks read them from
the environment of the Claude Code process.

| Variable | Default | Used by | Meaning |
|----------|---------|---------|---------|
| `CONTEXT_KIT_NOTES` | `NOTES.md` | hooks | Notes file the hooks name (relative to the working dir, or absolute) |
| `CONTEXT_KIT_TRACKER_HINT` | unset | SessionStart hook | Text for an optional tracker step, e.g. `call the tracker's "my open items" tool` |
| `CONTEXT_KIT_TRACKER_CMD` | unset | SessionStart hook | Optional shell command whose output (first 40 lines; 10 s limit when `timeout` or `gtimeout` is installed) is shown as open items |
| `CONTEXT_KIT_STATE_DIR` | `~/.local/state/context-kit` | hooks | Compaction log and per-session markers |
| `CONTEXT_KIT_SOCKET_PREFIX` | `cs-` | scripts | tmux socket = prefix + slug |
| `CONTEXT_KIT_TMUX_SESSION` | `main` | scripts | tmux session name inside each socket |
| `CONTEXT_KIT_TMUX` | `tmux` | scripts | tmux command (e.g. a wrapper that runs it as another user); then set `CONTEXT_KIT_SOCKET_DIR` or `CONTEXT_KIT_SESSIONS`, since discovery looks in your own socket directory |
| `CONTEXT_KIT_MIN_CTX` | `20` | boundary, sweep | Compact at or above this ctx % |
| `CONTEXT_KIT_WARN_CTX` | `70` | ctx-watch | Report at or above this ctx % |
| `CONTEXT_KIT_KEEP_DIR` | `~/.config/context-kit/keep` | boundary | `<slug>.txt`, else `_generic.txt`, else a built-in text |
| `CONTEXT_KIT_LOG_DIR` | `~/.local/state/context-kit` | scripts | `compact.log` |
| `CONTEXT_KIT_LOCK_DIR` | `~/.local/state/context-kit/lock` | session, boundary | Per-session compaction locks (separate from `CONTEXT_KIT_LOG_DIR`) |
| `CONTEXT_KIT_CONFIRM_SLEEP` | `1` | compact-session | Seconds between the two idle checks before typing `/compact` |
| `CONTEXT_KIT_SESSIONS` | discover sockets | sweep, watch | Space-separated slugs |
| `CONTEXT_KIT_SOCKET_DIR` | `$TMUX_TMPDIR/tmux-<your uid>` | sweep, watch | Where discovery looks for sockets; set it (or `CONTEXT_KIT_SESSIONS`) when `CONTEXT_KIT_TMUX` runs tmux as another user |
| `CONTEXT_KIT_SKIP` | empty | sweep | Slugs never swept (the coordinator itself) |
| `CONTEXT_KIT_TRIES`, `CONTEXT_KIT_RETRY_SLEEP` | `6`, `20` | boundary | Attempts and seconds between them for a busy session or text in the input box |
| `CONTEXT_KIT_SETTLE_SLEEP` | `15` | boundary | Seconds to wait after sending `/compact` |
| `CONTEXT_KIT_POLL_SLEEP` | `8` / `10` | boundary | Seconds between checks while waiting for the compaction |
| `CONTEXT_KIT_PROMPT_CHAR` | `❯` | scripts | Input-box prompt character |
| `CONTEXT_KIT_DRY_RUN` | unset | sweep | Print instead of compacting (empty, `0`, `false`, `no` and `off` are off; anything else is on) |
| `CONTEXT_KIT_SESSION_DIR` | `~/.config/context-kit/sessions` | session-run | Per-session `.env` files |

### Tracker (optional)

With neither tracker variable set, the hooks say only "read your notes file". Any tracker works, for
example a task-tracker MCP server: set `CONTEXT_KIT_TRACKER_HINT` to tell the agent to call its
"my open items" tool, or `CONTEXT_KIT_TRACKER_CMD` to a CLI that lists them.

## Hooks, as verified against the Claude Code docs

- `SessionStart` matchers: `startup`, `resume`, `clear`, `compact`. Plain stdout of the hook is added to the model's context.
- `PreCompact` matchers: `manual`, `auto`; input has `trigger` and `custom_instructions`. Its stdout is **not** agent context; it is used as extra
  instructions for the compaction summary. So the hook records the event to a log and a marker file, and the next
  `SessionStart` (source `compact`) shows the marker to the agent.
- Plugin hooks live in `hooks/hooks.json` under a top-level `"hooks"` key; `${CLAUDE_PLUGIN_ROOT}` is the plugin directory.

## Limits

- The scripts read the terminal. They depend on the status line printing `ctx NN%` and on Claude Code's
  prompt and spinner text (`❯`, `… (12s`, `esc to interrupt`, `Compacting conversation`). A Claude Code
  update that changes these breaks idle detection; the scripts then fail safe (they treat unknown screens as busy).
- Idle detection is a heuristic. A race is possible between the check and the keystrokes.
- `/compact` is typed text: keep-lists are limited to 800 characters.
- A compaction summary is still lossy. The kit makes the loss harmless only if agents really keep their notes current.
- Hooks cannot make an agent read the notes file; they remind it.
- Tested with tmux 3.5 and bash 5 on Linux, Claude Code 2.1.348. macOS needs GNU sed/grep/readlink (and `gtimeout` from coreutils for the tracker time limit) or edits.
- Only for sessions you own: never use it to type into someone else's session.

## Development

```
tests/run.sh                                        # about 20 s; needs tmux and jq, no Claude Code
shellcheck -x -P SCRIPTDIR bin/* lib/lib.sh hooks/*.sh tests/run.sh
claude plugin validate .
```

`tests/run.sh` starts its own tmux server in a temp directory with fake Claude Code screens
(idle, dim and grey suggestions, typed text, spinners, dialogs), so it never touches real
sessions. To try the scripts by hand, do the same: set `TMUX_TMPDIR` to an empty directory and
`CONTEXT_KIT_SOCKET_PREFIX` to something of your own.

## License

BSD 2-Clause, see `LICENSE`. Copyright (c) 2026, Alex Le Heux.
