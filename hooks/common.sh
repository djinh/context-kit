# shellcheck shell=bash disable=SC2034
# Shared by the hook scripts. Reads the hook's JSON from stdin into HOOK_JSON.
#   CONTEXT_KIT_NOTES      notes file, absolute or relative to the working dir (default NOTES.md)
#   CONTEXT_KIT_STATE_DIR  where the compaction log and markers go (default ~/.local/state/context-kit)
HOOK_JSON=$(cat)
NOTES=${CONTEXT_KIT_NOTES:-NOTES.md}
STATE_DIR=${CONTEXT_KIT_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/context-kit}

# json_field NAME: top-level string field of the hook input, empty if absent. Uses jq when present.
# Without jq, falls back to matching the first "NAME": "value" pair across any JSON whitespace
# (including line breaks); a nested key of the same name is not supported.
json_field() {
	if command -v jq >/dev/null 2>&1; then
		printf '%s' "$HOOK_JSON" | jq -r --arg k "$1" '.[$k] // empty' 2>/dev/null
	else
		printf '%s\n' "$HOOK_JSON" | awk -v k="$1" '
			{ s = s (NR > 1 ? "\n" : "") $0 }
			END {
				pat = "\"" k "\"[ \t\r\n]*:[ \t\r\n]*\"[^\"]*\""
				if (match(s, pat)) {
					m = substr(s, RSTART, RLENGTH)
					sub(/^"[^"]*"[ \t\r\n]*:[ \t\r\n]*"/, "", m)
					sub(/"$/, "", m)
					if (m != "") print m
				}
			}
		'
	fi
}
# Session ids are used in file names: keep only safe characters.
safe_id() { printf '%s' "${1:-unknown}" | tr -c 'A-Za-z0-9._-' '_'; }
