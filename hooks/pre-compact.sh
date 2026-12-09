#!/usr/bin/env bash
# PreCompact hook (fires for manual and automatic compaction).
# 1. Records the event: a log line, and a per-session marker that the SessionStart(compact)
#    hook shows to the agent afterwards.
# 2. Prints a short line on stdout. For PreCompact, stdout is used as extra instructions for the
#    compaction summary (not as agent context), so it asks the summary to keep the notes pointer.
# It never blocks compaction (always exits 0).
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
. "$here/common.sh"

trigger=$(json_field trigger)
sid=$(safe_id "$(json_field session_id)")
now=$(date '+%F %T')
{
	mkdir -p "$STATE_DIR" &&
		printf '%s %s compaction (%s) in %s\n' "$now" "$sid" "${trigger:-?}" "$PWD" >> "$STATE_DIR/compactions.log" &&
		printf '%s (%s)\n' "$now" "${trigger:-?}" > "$STATE_DIR/last-compaction-$sid"
} 2>/dev/null || true

echo "In the summary, keep the path of the notes file ($NOTES), the current task and the next step, open items, and decisions made with the human."
exit 0
