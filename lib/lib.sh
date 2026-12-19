# shellcheck shell=bash disable=SC2034
# context-kit shared helpers. Sourced by the other scripts; not executable.
#
# Configuration (all optional, environment variables):
#   CONTEXT_KIT_TMUX            tmux binary or command            (default: tmux)
#   CONTEXT_KIT_SOCKET_PREFIX   tmux socket = PREFIX + slug       (default: cs-)
#   CONTEXT_KIT_TMUX_SESSION    tmux session name in each socket  (default: main)
#   CONTEXT_KIT_MIN_CTX         compact at or above this ctx %    (default: 20)
#   CONTEXT_KIT_WARN_CTX        watchdog threshold, ctx %         (default: 70)
#   CONTEXT_KIT_KEEP_DIR        keep-lists: <slug>.txt, _generic.txt
#                               (default: ~/.config/context-kit/keep)
#   CONTEXT_KIT_LOG_DIR         logs                              (default: ~/.local/state/context-kit)
#   CONTEXT_KIT_SESSIONS        space-separated slugs for sweep/watch
#                               (default: discover sockets named PREFIX*)
#   CONTEXT_KIT_SOCKET_DIR      directory for socket discovery
#                               (default: ${TMUX_TMPDIR:-/tmp}/tmux-$(id -u))
#   CONTEXT_KIT_SKIP            slugs the sweep must never touch (e.g. the coordinator)
#   CONTEXT_KIT_PROMPT_CHAR     input-box prompt character        (default: ❯)

CK_TMUX=${CONTEXT_KIT_TMUX:-tmux}
CK_PREFIX=${CONTEXT_KIT_SOCKET_PREFIX:-cs-}
CK_SESSION=${CONTEXT_KIT_TMUX_SESSION:-main}
CK_MIN=${CONTEXT_KIT_MIN_CTX:-20}
CK_WARN=${CONTEXT_KIT_WARN_CTX:-70}
CK_KEEP_DIR=${CONTEXT_KIT_KEEP_DIR:-$HOME/.config/context-kit/keep}
CK_LOG_DIR=${CONTEXT_KIT_LOG_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/context-kit}
CK_PROMPT=${CONTEXT_KIT_PROMPT_CHAR:-❯}
CK_PROMPT_RE=$(printf '%s' "$CK_PROMPT" | sed 's~[][\\.*^$+?(){}|]~\\&~g')

ck_now() { date '+%F %T'; }
ck_log() { mkdir -p "$CK_LOG_DIR"; printf '%s %s\n' "$(ck_now)" "$*" | tee -a "$CK_LOG_DIR/compact.log"; }

# ck_tmux SLUG TMUX-ARGS...
ck_tmux() { local slug=$1; shift; $CK_TMUX -L "$CK_PREFIX$slug" "$@"; }

# ck_pane_id SLUG: prints the id (%N) of the session's first-created pane (lowest numeric id),
# or nothing and returns non-zero if the session or a pane cannot be found.
# session-run starts Claude in the session's first pane; later splits or windows are ignored.
ck_pane_id() {
	local panes id
	panes=$(ck_tmux "$1" list-panes -s -t "=$CK_SESSION:" -F '#{pane_id}' 2>/dev/null) || return 1
	id=$(printf '%s\n' "$panes" | sed -En 's/^%([0-9]+)$/\1/p' | sort -n | sed -n '1p')
	[ -n "$id" ] || return 1
	printf '%%%s\n' "$id"
}

# ck_pane_raw SLUG [PANE]: visible text of PANE (default: the session's first-created pane),
# colours kept (-e) so dim ghost text can be recognised.
ck_pane_raw() {
	local pane=${2:-}
	if [ -z "$pane" ]; then pane=$(ck_pane_id "$1") || return 1; fi
	ck_tmux "$1" capture-pane -e -p -t "$pane" 2>/dev/null
}

# Pane text with ghost text and all other escapes removed, no-break spaces turned into spaces.
# Claude Code draws a suggestion after the prompt; it is not typed text. Older versions draw it
# dim (ESC[2m ... ESC[0m or ESC[22m), newer ones grey (ESC[38;5;240m ... ESC[39m). A grey span is
# dropped only when no other escape sits inside it, so typed text next to a suggestion is kept
# and the input box then counts as not empty (fail safe).
ck_pane() {
	local raw
	raw=$(ck_pane_raw "$@") || return
	printf '%s\n' "$raw" |
		sed -E $'s/\x1b\\[2m[^\x1b]*(\x1b\\[(0|22)m)?//g; s/\x1b\\[38;5;240m[^\x1b]*\x1b\\[39m//g; s/\x1b\\[[0-9;]*m//g; s/\xc2\xa0/ /g'
}

# ck_ctx SLUG [PANE]: prints the integer from the last "ctx NN%" in the pane, or nothing.
ck_ctx() { { ck_pane "$@" || true; } | { grep -Eo 'ctx [0-9]+%' || true; } | tail -1 | tr -dc '0-9'; }

# ck_state SLUG [PANE]: prints one of  busy | typed | idle | gone
#   busy  a turn is running (spinner line, "esc to interrupt" or "Running N shell command"),
#         or the pane is blank / has no prompt visible
#   typed the input box holds text (on the last prompt line or between it and the bottom rule);
#         never type over it
#   idle  empty input box, no turn running
#   gone  the session or pane does not exist
ck_state() {
	local pane tail match line_no prompt after rule_no
	if [ -z "${2:-}" ]; then
		ck_tmux "$1" has-session -t "=$CK_SESSION" 2>/dev/null || { echo gone; return 0; }
	fi
	pane=$(ck_pane "$@") || { echo gone; return 0; }
	tail=$(printf '%s\n' "$pane" | { grep -v '^[[:space:]]*$' || true; } | tail -12)
	if printf '%s\n' "$tail" | grep -Eq '… \([0-9]+(h|m|s)|esc to interrupt|Running [0-9]+ shell command'; then echo busy; return 0; fi
	match=$(printf '%s\n' "$tail" | { grep -En "^${CK_PROMPT_RE}" || true; } | tail -1)
	if [ -z "$match" ]; then echo busy; return 0; fi   # blank pane or no prompt visible (dialog, startup, mid-redraw)
	line_no=${match%%:*}
	prompt=${match#*:}
	if ! printf '%s\n' "$prompt" | grep -Eq "^${CK_PROMPT_RE}[[:space:]]*$"; then echo typed; return 0; fi
	after=$(printf '%s\n' "$tail" | tail -n +"$((line_no + 1))")
	rule_no=$(printf '%s\n' "$after" | { grep -En '^[[:space:]]*(─[[:space:]]*){3,}$' || true; } | sed -n '1s/:.*//p')
	if [ -n "$rule_no" ] && [ "$rule_no" -gt 1 ]; then echo typed; return 0; fi
	echo idle
}

# ck_sessions: slugs to act on.
ck_sessions() {
	if [ -n "${CONTEXT_KIT_SESSIONS:-}" ]; then printf "%s\n" "$CONTEXT_KIT_SESSIONS" | tr " " "\n"; return; fi
	local d f base s; d=${CONTEXT_KIT_SOCKET_DIR:-${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)}
	for f in "$d/$CK_PREFIX"*; do
		[ -S "$f" ] || continue
		base=${f#"$d/"}
		s=${base#"$CK_PREFIX"}
		if ck_tmux "$s" has-session -t "=$CK_SESSION" 2>/dev/null; then printf '%s\n' "$s"; fi
	done
}
