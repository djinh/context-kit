#!/usr/bin/env bash
# Claude Code status line command: prints  "<model> | <dir> | ctx NN%".
# The "ctx NN%" text is what compact-boundary and ctx-watch read from the tmux pane.
# Install in settings.json:  "statusLine": {"type": "command", "command": "/path/to/context-kit/bin/statusline.sh"}
# Needs jq. Claude Code passes JSON on stdin; context_window.used_percentage may be null early in a session.
if ! command -v jq >/dev/null 2>&1; then echo "ctx ? (jq missing)"; exit 0; fi
out=$(jq -r '
  (.model.display_name // "claude") as $m
  | ((.workspace.current_dir // .cwd // "") | split("/") | last) as $d
  | (.context_window.used_percentage) as $p
  | "\($m) | \($d) | ctx " + (if $p == null then "?" else "\($p | floor)%" end)
' 2>/dev/null) || out=
if [ -n "$out" ]; then
	printf '%s\n' "$out"
else
	echo "ctx ?"
fi
