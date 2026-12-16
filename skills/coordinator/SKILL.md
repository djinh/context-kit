---
name: coordinator
description: For the coordinator session only. How to keep the context windows of a swarm of long-lived Claude Code sessions healthy with compact-boundary, compact-sweep and ctx-watch. Use when asked to compact a session, to check context use, or to set up or review the periodic sweep.
---

# Coordinator: managing other sessions' context

Only the coordinator session runs these tools. Workers never compact each other, and no
session can compact itself (`/compact` has to be typed into its pane from outside).

The scripts live in the plugin's `bin/` directory (`${CLAUDE_PLUGIN_ROOT}/bin`) or in your
clone of the kit. Each session runs in its own tmux socket (`<prefix><slug>`, session `main`)
and its status line prints `ctx NN%` (see `bin/statusline.sh`). All settings are
`CONTEXT_KIT_*` environment variables; see the README.

## Thresholds

| ctx | what to do |
|-----|-----------|
| below 20% | nothing. `compact-boundary` only logs. |
| 20% or more, session idle | compact at its next clean point (the sweep does this). |
| 70% or more | the watchdog reports it. Compact at the first clean point, do not let it ride. |

## Tools

- `ctx-watch [-a]`: one line per session at or above the 70% threshold (`-a`: all sessions).
  Exit 1 when any session is over. Run it in each review.
- `compact-boundary SLUG [NOTE]`: use when a session reports a clean point, or when you
  decide to compact it. Reads ctx%; below the minimum it only logs. Otherwise it waits for the
  session to be idle, types `/compact <keep-list>`, waits for it to finish and logs ctx before
  and after. It retries while the session is busy and gives up after a few tries (exit 1);
  try again later.
- `compact-sweep`: for every session that is idle with an empty input box and at or above 20%,
  runs `compact-boundary`. Run it every couple of hours from the systemd timer
  (`systemd/context-kit-sweep.timer`) or from your own review loop. Put yourself in
  `CONTEXT_KIT_SKIP`.
- `compact-session SLUG [KEEP]`: the guarded typer underneath. Use it directly only for a
  hand-written keep-list.

## Writing a keep-list

Put it in `$CONTEXT_KIT_KEEP_DIR/<slug>.txt` (else `_generic.txt`). One short paragraph,
under 800 characters (a longer line is taken by the input box as a paste and `/compact`
stops being a command). Say what must survive and point at files for detail:

> Keep: the current task and its state, decisions made with the human, open items, the
> file paths in use, the next step. Details are in NOTES.md; read it first afterwards.

Update a worker's keep-list when its job changes.

## Never type over someone's text

Before typing into a pane, make sure the input box is empty. The scripts check this and
refuse (exit 4, or `typed` in the sweep). Do not work around it. Dim or grey text after the
prompt is a Claude Code suggestion, not typed text; the scripts ignore it
(`tmux capture-pane -e` shows it as an ESC[2m or ESC[38;5;240m span). A session at a permission prompt or dialog
counts as busy: leave it alone.

## After compaction

The session gets a SessionStart hook reminder to read its notes file. If it does not
(plugin not installed), tell it in its pane once the input box is empty.
