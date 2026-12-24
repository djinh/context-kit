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
#   CONTEXT_KIT_LOCK_DIR        per-session compaction locks      (default: ~/.local/state/context-kit/lock)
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
CK_LOCK_DIR=${CONTEXT_KIT_LOCK_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/context-kit/lock}
CK_PROMPT=${CONTEXT_KIT_PROMPT_CHAR:-❯}
CK_PROMPT_RE=$(printf '%s' "$CK_PROMPT" | sed 's~[][\\.*^$+?(){}|]~\\&~g')
_CK_LOCKED_PATH=
_CK_SLEEP_PID=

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

# Strip ANSI SGR escapes and turn no-break spaces into regular spaces.
ck_strip() {
	sed -E $'s/\x1b\\[[0-9;]*m//g; s/\xc2\xa0/ /g'
}

# Pane text with escapes removed (keeping all words) and no-break spaces turned into spaces.
ck_pane() {
	local raw
	raw=$(ck_pane_raw "$@") || return
	printf '%s\n' "$raw" | ck_strip
}

# ck_ctx SLUG [PANE]: prints the integer (0..100) from the last "ctx NN%" below the last prompt
# line (or in the last 12 non-blank lines when no prompt line is visible), or nothing.
ck_ctx() {
	local pane nonblank line_no region val
	pane=$(ck_pane "$@") || return 0
	nonblank=$(printf '%s\n' "$pane" | { grep -v '^[[:space:]]*$' || true; })
	[ -n "$nonblank" ] || return 0
	line_no=$(printf '%s\n' "$nonblank" | { grep -En "^${CK_PROMPT_RE}" || true; } | tail -1 | sed 's/:.*//')
	if [ -n "$line_no" ]; then
		region=$(printf '%s\n' "$nonblank" | tail -n +"$((line_no + 1))")
	else
		region=$(printf '%s\n' "$nonblank" | tail -12)
	fi
	[ -n "$region" ] || return 0
	val=$(printf '%s\n' "$region" | { grep -Eo 'ctx [0-9]+%' || true; } | tail -1 | tr -dc '0-9')
	[ -n "$val" ] || return 0
	val=$(printf '%s' "$val" | sed 's/^0*\([0-9]\)/\1/')
	if [ "${#val}" -le 3 ] && [ "$val" -le 100 ]; then
		printf '%s\n' "$val"
	fi
}

# Return 0 if ANSI SGR escapes in $1 leave the foreground colour grey (38;5;240).
ck_prefix_is_grey() {
	local s=$1 esc=$'\x1b' seq grey=0 IFS=';'
	local -a p
	local i n
	while [[ $s == *"${esc}["*m* ]]; do
		s=${s#*"${esc}["}
		seq=${s%%m*}
		case $seq in *[!0-9\;]*) continue ;; esac
		s=${s#*m}
		[ -n "$seq" ] || seq=0
		# shellcheck disable=SC2206  # intentional word splitting on IFS=';'
		p=($seq)
		n=${#p[@]}
		i=0
		while [ "$i" -lt "$n" ]; do
			case ${p[$i]} in
			'' | 0 | 39) grey=0 ;;
			38)
				if [ $((i + 2)) -lt "$n" ] && [ "${p[$((i + 1))]}" = 5 ]; then
					if [ "${p[$((i + 2))]}" = 240 ]; then grey=1; else grey=0; fi
					i=$((i + 2))
				elif [ $((i + 4)) -lt "$n" ] && [ "${p[$((i + 1))]}" = 2 ]; then
					grey=0
					i=$((i + 4))
				fi
				;;
			48)
				if [ $((i + 2)) -lt "$n" ] && [ "${p[$((i + 1))]}" = 5 ]; then
					i=$((i + 2))
				elif [ $((i + 4)) -lt "$n" ] && [ "${p[$((i + 1))]}" = 2 ]; then
					i=$((i + 4))
				fi
				;;
			3[0-7] | 9[0-7]) grey=0 ;;
			esac
			i=$((i + 1))
		done
	done
	[ "$grey" = 1 ]
}

# ck_state SLUG [PANE]: prints one of  busy | typed | idle | gone
#   busy  a turn is running (spinner line, "esc to interrupt", "Running N shell command",
#         or grey prompt), a dialog/question or unknown content is below the prompt,
#         or the pane is blank / has no prompt visible
#   typed the input box holds text (on the last prompt line or between it and the bottom rule);
#         never type over it
#   idle  empty input box (after stripping any suggestion), no turn running, and only the box
#         rule, status line and footer lines below the prompt
#   gone  the session or pane does not exist
ck_state() {
	local raw plain tail_num tail_plain match tail_idx rest_match raw_line_no
	local non_prompt raw_prompt prefix rest rest_clean after rule_no inside below
	local first_below below_rest below_count
	raw=$(ck_pane_raw "$@") || { echo gone; return 0; }
	plain=$(printf '%s\n' "$raw" | ck_strip)
	tail_num=$(printf '%s\n' "$plain" | { grep -nv '^[[:space:]]*$' || true; } | tail -12)
	if [ -z "$tail_num" ]; then echo busy; return 0; fi
	match=$(printf '%s\n' "$tail_num" | { grep -En "^[0-9]+:${CK_PROMPT_RE}" || true; } | tail -1)
	if [ -z "$match" ]; then echo busy; return 0; fi   # blank pane or no prompt visible (dialog, startup, mid-redraw)
	tail_idx=${match%%:*}
	rest_match=${match#*:}
	raw_line_no=${rest_match%%:*}
	tail_plain=$(printf '%s\n' "$tail_num" | sed 's/^[0-9]*://')

	# Look for busy signs in the full text of the last 12 non-blank lines, excluding the prompt
	# line itself so a suggestion containing "esc to interrupt" is not taken as busy.
	non_prompt=$(printf '%s\n' "$tail_plain" | sed "${tail_idx}d")
	if printf '%s\n' "$non_prompt" | grep -Eq '… \([0-9]+(h|m|s)|esc to interrupt|Running [0-9]+ shell command'; then
		echo busy; return 0
	fi

	# A grey prompt character marks a running turn or an earlier user message in scrollback.
	raw_prompt=$(printf '%s\n' "$raw" | sed -n "${raw_line_no}p")
	prefix=${raw_prompt%%"$CK_PROMPT"*}
	if ck_prefix_is_grey "$prefix"; then echo busy; return 0; fi

	# Below the prompt: optional bottom box rule, then only the status line and lines under it.
	after=$(printf '%s\n' "$tail_plain" | tail -n +"$((tail_idx + 1))")
	rule_no=$(printf '%s\n' "$after" | { grep -En '^[[:space:]]*(─[[:space:]]*){3,}$' || true; } | sed -n '1s/:.*//p')
	inside=
	if [ -n "$rule_no" ]; then
		if [ "$rule_no" -gt 1 ]; then
			inside=$(printf '%s\n' "$after" | sed -n "1,$((rule_no - 1))p")
		fi
		below=$(printf '%s\n' "$after" | tail -n +"$((rule_no + 1))")
	else
		below=$after
	fi

	if [ -n "$below" ]; then
		if printf '%s\n' "$below" | grep -Eq '^[[:space:]]*[0-9]+\.[[:space:]]|^[[:space:]]*[●✻✶]'; then
			echo busy; return 0
		fi
		first_below=$(printf '%s\n' "$below" | sed -n '1p')
		below_rest=$(printf '%s\n' "$below" | tail -n +2)
		below_count=$(printf '%s\n' "$below" | wc -l | tr -d ' ')
		if printf '%s\n' "$first_below" | grep -Eq 'ctx ([0-9]+%|\?)' &&
			{ ! printf '%s\n' "$first_below" | grep -Eq '\?[[:space:]]*$' ||
				printf '%s\n' "$first_below" | grep -Eq 'ctx \?[[:space:]]*$'; }; then
			if [ "$below_count" -gt 4 ]; then echo busy; return 0; fi
		elif printf '%s\n' "$first_below" | grep -Eq '^[[:space:]]+[^[:space:]].*( \| | · )' &&
			! printf '%s\n' "$first_below" | grep -Eq '\?[[:space:]]*$'; then
			if [ "$below_count" -gt 4 ]; then echo busy; return 0; fi
		elif printf '%s\n' "$first_below" | grep -Eq '^[[:space:]]*(⏵|⏸|\? for shortcuts|Context left until auto-compact|Auto-compact)|shift\+tab to cycle'; then
			if [ "$below_count" -gt 3 ]; then echo busy; return 0; fi
		else
			echo busy; return 0
		fi
		if [ -n "$below_rest" ] && printf '%s\n' "$below_rest" | grep -Eq '\?[[:space:]]*$'; then
			echo busy; return 0
		fi
	fi

	if [ -n "$inside" ]; then
		if printf '%s\n' "$inside" | grep -Eq '^[[:space:]]*[0-9]+\.[[:space:]]|\?[[:space:]]*$'; then
			echo busy; return 0
		fi
		echo typed; return 0
	fi

	# Strip dim or grey suggestion spans only behind the prompt character on the prompt line.
	# A grey span containing another escape is kept so mixed typed+grey text fails safe as typed.
	rest=${raw_prompt#*"$CK_PROMPT"}
	rest_clean=$(printf '%s\n' "$rest" |
		sed -E $'s/\x1b\\[2m[^\x1b]*(\x1b\\[(0|22)m)?//g; s/\x1b\\[38;5;240m[^\x1b]*\x1b\\[(39|0)m//g' |
		ck_strip)
	if ! printf '%s\n' "$rest_clean" | grep -Eq '^[[:space:]]*$'; then echo typed; return 0; fi
	echo idle
}

# Safe lock directory path for a session slug (readable prefix + checksum prevents collisions).
ck_lock_path() {
	local slug=$1 safe hash
	safe=$(printf '%s' "$slug" | LC_ALL=C tr -c 'A-Za-z0-9_-' '_' | cut -c1-40)
	hash=$(printf '%s' "$slug" | cksum | awk '{print $1 "-" $2}')
	printf '%s/%s-%s.lock\n' "$CK_LOCK_DIR" "$safe" "$hash"
}

# Return 0 if PID is alive (or owned by another user, fail safe); 1 if gone.
ck_pid_alive() {
	local pid=$1 err rc=0
	case $pid in '' | *[!0-9]*) return 1 ;; esac
	err=$(kill -0 "$pid" 2>&1) || rc=$?
	if [ "$rc" -eq 0 ]; then return 0; fi
	case $err in *[Pp]ermit* | *EPERM*) return 0 ;; esac
	return 1
}

# Interruptible sleep so signal traps (HUP/INT/TERM) can release locks without delay.
ck_sleep() {
	[ "${1:-0}" != 0 ] || return 0
	sleep "$1" &
	_CK_SLEEP_PID=$!
	wait "$_CK_SLEEP_PID" 2>/dev/null || true
	_CK_SLEEP_PID=
}

# Release the lock owned by this process (idempotent).
ck_lock_release() {
	local lock=${_CK_LOCKED_PATH:-} cur_pid
	if [ -n "${_CK_SLEEP_PID:-}" ]; then
		kill "$_CK_SLEEP_PID" 2>/dev/null || true
		_CK_SLEEP_PID=
	fi
	[ -n "$lock" ] || return 0
	_CK_LOCKED_PATH=
	cur_pid=$(cat "$lock/pid" 2>/dev/null || true)
	if [ -z "$cur_pid" ] || [ "$cur_pid" = "$$" ]; then
		# Rename out of the way first so a concurrent stale-takeover probe cannot race with rm.
		if mv "$lock" "$lock.rm.$$" 2>/dev/null; then
			rm -rf "$lock.rm.$$" 2>/dev/null || true
		else
			rm -rf "$lock" 2>/dev/null || true
		fi
	fi
}

# Acquire the per-session mkdir lock for SLUG.
# Returns: 0 acquired (or already held by parent via CK_LOCK_HELD/CK_LOCK_PID),
#          1 held by another live process (one line on stderr),
#          2 lock directory cannot be created or written (error on stderr).
ck_lock_acquire() {
	local slug=$1 lock pid cur_pid
	lock=$(ck_lock_path "$slug")
	if [ "${CK_LOCK_HELD:-}" = "$lock" ] && [ -n "${CK_LOCK_PID:-}" ] &&
		[ "$(cat "$lock/pid" 2>/dev/null || true)" = "$CK_LOCK_PID" ]; then
		return 0
	fi
	if ! mkdir -p "$CK_LOCK_DIR" 2>/dev/null; then
		echo "$slug: cannot create lock directory $CK_LOCK_DIR" >&2
		return 2
	fi
	if mkdir "$lock" 2>/dev/null; then
		_CK_LOCKED_PATH=$lock
		if ! printf '%s\n' "$$" > "$lock/pid" 2>/dev/null; then
			ck_lock_release
			echo "$slug: cannot write lock in $CK_LOCK_DIR" >&2
			return 2
		fi
		return 0
	fi
	if [ ! -d "$lock" ]; then
		echo "$slug: cannot create lock in $CK_LOCK_DIR" >&2
		return 2
	fi
	# Lock exists: read owner pid (give a brand-new creator a moment to write it).
	pid=$(cat "$lock/pid" 2>/dev/null || true)
	if [ -z "$pid" ]; then
		sleep 0.1
		pid=$(cat "$lock/pid" 2>/dev/null || true)
	fi
	if [ -z "$pid" ]; then
		if [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null || true)" ] &&
			mkdir "$lock/takeover.empty" 2>/dev/null; then
			if [ ! -s "$lock/pid" ]; then
				if printf '%s\n' "$$" > "$lock/pid.tmp.$$" 2>/dev/null &&
					mv -f "$lock/pid.tmp.$$" "$lock/pid" 2>/dev/null; then
					rmdir "$lock/takeover.empty" 2>/dev/null || true
					_CK_LOCKED_PATH=$lock
					return 0
				fi
				rm -f "$lock/pid.tmp.$$" 2>/dev/null || true
				rmdir "$lock/takeover.empty" 2>/dev/null || true
				echo "$slug: cannot update lock in $CK_LOCK_DIR" >&2
				return 2
			fi
			rmdir "$lock/takeover.empty" 2>/dev/null || true
		fi
		echo "$slug: lock held (initializing), not compacting" >&2
		return 1
	fi
	case $pid in
	*[!0-9]*)
		echo "$slug: invalid lock pid, not compacting" >&2
		return 1
		;;
	esac
	if ck_pid_alive "$pid"; then
		echo "$slug: lock held by pid $pid, not compacting" >&2
		return 1
	fi
	# Owner is gone: atomic in-place takeover via a subdir named after the dead pid,
	# then re-check pid so two concurrent takeovers cannot clobber each other.
	if mkdir "$lock/takeover.$pid" 2>/dev/null; then
		cur_pid=$(cat "$lock/pid" 2>/dev/null || true)
		if [ "$cur_pid" = "$pid" ]; then
			if printf '%s\n' "$$" > "$lock/pid.tmp.$$" 2>/dev/null &&
				mv -f "$lock/pid.tmp.$$" "$lock/pid" 2>/dev/null; then
				rmdir "$lock/takeover.$pid" 2>/dev/null || true
				_CK_LOCKED_PATH=$lock
				return 0
			fi
			rm -f "$lock/pid.tmp.$$" 2>/dev/null || true
			rmdir "$lock/takeover.$pid" 2>/dev/null || true
			echo "$slug: cannot update lock in $CK_LOCK_DIR" >&2
			return 2
		fi
		rmdir "$lock/takeover.$pid" 2>/dev/null || true
	fi
	echo "$slug: lock held by another process, not compacting" >&2
	return 1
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
