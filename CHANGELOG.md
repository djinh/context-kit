# Changelog

## 0.1.0

- Rules page for agents' CLAUDE.md (`rules/CONTEXT-RULES.md`).
- Claude Code plugin: SessionStart hook (reminds the agent to read its notes file, optional
  tracker step), PreCompact hook (logs the compaction, leaves a marker the next
  SessionStart shows), `coordinator` skill.
- Coordinator scripts: `compact-session`, `compact-boundary`, `compact-sweep`, `ctx-watch`,
  `statusline.sh`, `session-run`.
- Example systemd user units: session runner, sweep service and timer.
