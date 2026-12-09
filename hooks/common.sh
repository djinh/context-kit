# shellcheck shell=bash disable=SC2034
# Shared by the hook scripts. Reads the hook's JSON from stdin into HOOK_JSON.
#   CONTEXT_KIT_NOTES      notes file, absolute or relative to the working dir (default NOTES.md)
#   CONTEXT_KIT_STATE_DIR  where the compaction log and markers go (default ~/.local/state/context-kit)
HOOK_JSON=$(cat)
NOTES=${CONTEXT_KIT_NOTES:-NOTES.md}
STATE_DIR=${CONTEXT_KIT_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/context-kit}

# json_field NAME: top-level string field of the hook input, empty if absent. Uses jq when present.
json_field() {
	if command -v jq >/dev/null 2>&1; then
		printf '%s' "$HOOK_JSON" | jq -r --arg k "$1" '.[$k] // empty' 2>/dev/null
	else
		printf '%s' "$HOOK_JSON" | grep -Eo "\"$1\" *: *\"[^\"]*\"" | head -1 | sed -E 's/.*: *"(.*)"/\1/'
	fi
}
# Session ids are used in file names: keep only safe characters.
safe_id() { printf '%s' "${1:-unknown}" | tr -c 'A-Za-z0-9._-' '_'; }
