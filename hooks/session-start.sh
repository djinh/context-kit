#!/usr/bin/env bash
# SessionStart hook. Whatever it prints on stdout is added to the model's context
# (plain-text stdout of a SessionStart hook is context). Keep it short.
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
. "$here/common.sh"

source_kind=$(json_field source)
sid=$(safe_id "$(json_field session_id)")
marker=$STATE_DIR/last-compaction-$sid

case $source_kind in
	compact) echo "Your context was just compacted. Anything not written to disk may be lost." ;;
	resume)  echo "This session was resumed." ;;
	clear)   echo "The context was cleared." ;;
	*)       echo "A new session started." ;;
esac

if [ "$source_kind" = compact ] && [ -s "$marker" ]; then
	echo "Compaction record: $(cat "$marker")"
	rm -f "$marker" 2>/dev/null || true
fi

if [ -f "$NOTES" ]; then
	echo "Read your notes file first: $NOTES (standing rules, current state, open items, decisions)."
else
	echo "Your notes file $NOTES does not exist yet. Create it: standing rules, current state, open items, decisions made with the human. No secrets."
fi

# Optional tracker step. Both settings are optional; with neither set this block prints nothing.
if [ -n "${CONTEXT_KIT_TRACKER_HINT:-}" ]; then
	echo "Then: $CONTEXT_KIT_TRACKER_HINT"
fi
if [ -n "${CONTEXT_KIT_TRACKER_CMD:-}" ]; then
	# Prefer timeout, then gtimeout (GNU coreutils on macOS), else run without a limit of our own.
	# Drop stderr so shell errors never enter the agent's context.
	tcmd=
	if command -v timeout >/dev/null 2>&1; then
		tcmd=timeout
	elif command -v gtimeout >/dev/null 2>&1; then
		tcmd=gtimeout
	fi
	rc=0
	if [ -n "$tcmd" ]; then
		out=$("$tcmd" 10 bash -c "$CONTEXT_KIT_TRACKER_CMD" 2>/dev/null) || rc=$?
	else
		out=$(bash -c "$CONTEXT_KIT_TRACKER_CMD" 2>/dev/null) || rc=$?
	fi
	if [ -n "$out" ]; then
		printf 'Open items from the tracker:\n'
		printf '%s\n' "$out" | head -40
	fi
	# Said beside the output, not instead of it: the list may be incomplete.
	if [ -n "$tcmd" ] && [ "$rc" -eq 124 ]; then
		echo "Tracker command timed out (10 s)."
	elif [ "$rc" -ne 0 ]; then
		echo "Tracker command failed (exit $rc)."
	fi
fi
exit 0
