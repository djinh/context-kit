#!/usr/bin/env bash
# tests/run.sh: offline tests for context-kit. Needs bash, tmux, jq.
# Runs everything on a private tmux server directory (TMUX_TMPDIR in a temp dir) with its own
# socket prefix, so it never sees or touches real sessions. Fake panes draw Claude Code-like
# screens; no Claude Code and no login are needed. Takes about a minute.
set -u
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
export TMUX_TMPDIR=$tmp/tmux LC_ALL=C.UTF-8
mkdir -p "$TMUX_TMPDIR"
export CONTEXT_KIT_SOCKET_PREFIX=ckt- CONTEXT_KIT_LOG_DIR=$tmp/log CONTEXT_KIT_KEEP_DIR=$tmp/keep CONTEXT_KIT_LOCK_DIR=$tmp/lock CONTEXT_KIT_CONFIRM_SLEEP=0
unset CONTEXT_KIT_SESSIONS CONTEXT_KIT_SKIP CONTEXT_KIT_DRY_RUN CONTEXT_KIT_SOCKET_DIR CK_LOCK_HELD CK_LOCK_OWNER CK_LOCK_PID TMUX
pass=0 fail=0
cleanup() {
	for s in "$TMUX_TMPDIR"/tmux-*/*; do [ -S "$s" ] && tmux -S "$s" kill-server 2>/dev/null; done
	rm -rf "$tmp"
}
trap cleanup EXIT
ok()  { pass=$((pass + 1)); printf 'ok    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL  %s: %s\n' "$1" "$2"; }
nofile() { if [ -e "$2" ]; then bad "$1" "pane received input"; else ok "$1"; fi; }
check() { # check NAME EXPECTED ACTUAL
	if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected '$2', got '$3'"; fi
}

# Build a PATH directory with symlinks to everything on PATH except the listed command names.
path_without() { # path_without DIR EXCLUDE...
	local outdir=$1; shift
	local -a dirs
	local i d x
	mkdir -p "$outdir"
	IFS=: read -r -a dirs <<< "$PATH"
	for ((i = ${#dirs[@]} - 1; i >= 0; i--)); do
		d=${dirs[$i]}
		if [ -z "$d" ] || [ ! -d "$d" ]; then continue; fi
		(shopt -s nullglob; set -- "$d"/*; if [ $# -gt 0 ]; then ln -sf "$@" "$outdir/" 2>/dev/null || true; fi)
	done
	for x in "$@"; do
		rm -f "$outdir/$x"
	done
}

# fake pane: draws SCREEN (printf %b escapes), then reads lines into $tmp/recv-SLUG.
# A line starting with /compact redraws "Compacting conversation", then the screen with ctx 8%.
cat > "$tmp/fake.sh" <<'EOF'
#!/usr/bin/env bash
slug=$1 screen=$2 recv=$3
stty -echo 2>/dev/null
draw() { clear; printf '%b' "$1"; }
draw "$screen"
while IFS= read -r line; do
	printf '%s\n' "$line" >> "$recv"
	case $line in /compact*)
		draw '\n✻ Compacting conversation… (2s)\n'
		if [ "$slug" = stillcompacting ]; then continue; fi
		if [ "$slug" = noctxafter ]; then
			sleep 1
			next=${screen//ctx 45%/}
			draw "$next"
			continue
		fi
		sleep 3
		next=${screen//ctx 45%/ctx 8%}
		next=${next//ctx 44%/ctx 52%}
		draw "$next" ;;
	esac
done
EOF
chmod +x "$tmp/fake.sh"
nb=$'\xc2\xa0'
status='\n  Opus | work | ctx 45%\n'
# start the pane with the screen passed through the environment (keeps escapes intact)
pane() {
	CK_SCREEN=$2 tmux -L "ckt-$1" -f /dev/null new-session -d -s "${3:-main}" -x 120 -y 30 \
		-e "CK_SCREEN=$2" "$tmp/fake.sh '$1' \"\$CK_SCREEN\" '$tmp/recv-$1'"
}
. "$root/lib/lib.sh"

# --- 0. captured pane screens (no tmux) ------------------------------------------------------
panes_out=$("$root/tests/panes.sh")
panes_rc=$?
printf '%s\n' "$panes_out"
panes_pass=$(printf '%s\n' "$panes_out" | sed -n 's/^passed \([0-9]*\), failed \([0-9]*\)$/\1/p' | tail -1)
panes_fail=$(printf '%s\n' "$panes_out" | sed -n 's/^passed \([0-9]*\), failed \([0-9]*\)$/\2/p' | tail -1)
if [ -n "$panes_pass" ] && [ -n "$panes_fail" ]; then
	pass=$((pass + panes_pass))
	fail=$((fail + panes_fail))
elif [ "$panes_rc" -ne 0 ]; then
	fail=$((fail + 1))
fi

# --- 1. idle / typed / busy detection --------------------------------------------------------
pane idle      "● Done.\n\n❯ $nb\n$status"
pane dim       "● Done.\n\n❯ \e[2mtry: run the tests\e[0m\n$status"
pane grey      "● Done.\n\n❯ $nb\e[38;5;240mtry: run the tests\e[39m\n$status"
pane typed     "● Done.\n\n❯ hello there\n$status"
pane typedgrey "● Done.\n\n❯ fix the \e[38;5;240mtests please\e[39m\n$status"
pane greymixed "● Done.\n\n❯ \e[38;5;240mtry \e[1mthis\e[22m now\e[39m\n$status"
pane spinner   "✻ Leavening… (12s · ↓ 1.2k tokens · esc to interrupt)\n\n❯ $nb\n$status"
pane spinner2  "✻ Leavening… (3m 12s · ↓ 20.9k tokens)\n\n❯ $nb\n$status"
pane shell     "Running 1 shell command…\n\n❯ $nb\n$status"
pane dialog    "Do you want to proceed?\n  1. Yes\n  2. No\n$status"
pane prevprompt "❯ $nb\n● Done.\n\n❯ hello there\n$status"
pane noctx     "● Done.\n\n❯ $nb\n\n  Opus | work\n"
pane blank     ""
pane prefix    "● Done.\n\n❯ $nb\n$status" main-shell
pane logfail  "● Done.\n\n❯ $nb\n$status"
pane dotidle "● Done.\n\n. \n$status"
pane dottyped "● Done.\n\n. hello\n$status"
pane multiline "● Done.\n\n❯ $nb\n$status"
pane ctrlchars "● Done.\n\n❯ $nb\n$status"
pane keep800   "● Done.\n\n❯ $nb\n$status"
pane genkeep   "● Done.\n\n❯ $nb\n$status"
pane boxtyped  "● Done.\n\n────────\n❯ $nb\n  second line\n────────\n$status"
pane boxidle   "● Done.\n\n────────\n❯ $nb\n────────\n$status"
pane copymode  "● Done.\n\n❯ $nb\n$status"
pane twopane   "● Done.\n\n❯ $nb\n$status"
tmux -L "ckt-twopane" split-window -t "=main:" \
	-e 'CK_SCREEN=$ ls\n❯ \n' "$tmp/fake.sh 'twopane2' \"\$CK_SCREEN\" '$tmp/recv-twopane2'"
sleep 1
tmux -L "ckt-copymode" copy-mode -t "=main:"
check "state idle (empty prompt, no-break space)" idle "$(ck_state idle)"
check "state idle (dim suggestion)"               idle "$(ck_state dim)"
check "state idle (grey suggestion)"              idle "$(ck_state grey)"
check "state typed"                               typed "$(ck_state typed)"
check "state typed (typed text + grey suggestion)" typed "$(ck_state typedgrey)"
check "state typed (grey span with other escapes: fail safe)" typed "$(ck_state greymixed)"
check "state busy (spinner, esc to interrupt)"    busy "$(ck_state spinner)"
check "state busy (spinner with time)"            busy "$(ck_state spinner2)"
check "state busy (Running 1 shell command)"      busy "$(ck_state shell)"
check "state busy (dialog, no prompt)"            busy "$(ck_state dialog)"
check "state gone"                                gone "$(ck_state nosuch)"
check "ctx reading"                               45 "$(ck_ctx idle)"
check "state typed (empty prompt above typed input)" typed "$(ck_state prevprompt)"
check "state busy (blank pane)"                   busy "$(set -euo pipefail; ck_state blank)"
check "state gone (exact session match, not main-shell)" gone "$(ck_state prefix)"
out=$(set -euo pipefail; ck_ctx noctx); rc=$?
check "ctx reading missing exits 0"               0 "$rc"
check "ctx reading missing is empty"              "" "$out"
# shellcheck disable=SC2030  # the prompt char is changed on purpose in this subshell only
check "state idle (prompt char . is literal)" idle "$(CONTEXT_KIT_PROMPT_CHAR=. ; . "$root/lib/lib.sh"; ck_state dotidle)"
# shellcheck disable=SC2030  # the prompt char is changed on purpose in this subshell only
check "state typed (prompt char . is literal)" typed "$(CONTEXT_KIT_PROMPT_CHAR=. ; . "$root/lib/lib.sh"; ck_state dottyped)"
check "state typed (empty first line in input box)" typed "$(ck_state boxtyped)"
check "state idle (empty input box between rules)"  idle "$(ck_state boxidle)"
check "state busy (pane in copy mode)"              busy "$(ck_state copymode)"
check "state busy (pane_in_mode unreadable)"        busy "$(ck_pane_in_mode() { return 1; }; ck_state idle)"
out=$(set -euo pipefail; ck_pane_id nosuch); rc=$?
check "ck_pane_id missing session is empty" "" "$out"
if [ "$rc" -ne 0 ]; then ok "ck_pane_id missing session returns non-zero"; else bad "ck_pane_id missing session returns non-zero" "expected non-zero, got 0"; fi

# --- 2. compact-session guards --------------------------------------------------------------
"$root/bin/compact-session" typed "Keep: x" >/dev/null 2>&1; check "compact-session refuses typed text (exit 4)" 4 $?
"$root/bin/compact-session" spinner "Keep: x" >/dev/null 2>&1; check "compact-session refuses busy (exit 3)" 3 $?
"$root/bin/compact-session" nosuch "Keep: x" >/dev/null 2>&1; check "compact-session no session (exit 2)" 2 $?
"$root/bin/compact-session" keep800 "$(printf 'x%.0s' $(seq 800))" >/dev/null 2>&1; check "compact-session keep-list at the 800 limit (exit 0)" 0 $?
sleep 1
check "compact-session sends the whole 800-character keep-list" "/compact $(printf 'x%.0s' $(seq 800))" "$(cat "$tmp/recv-keep800" 2>/dev/null)"
"$root/bin/compact-session" idle "$(printf 'x%.0s' $(seq 801))" >/dev/null 2>&1; check "compact-session long keep-list (exit 5)" 5 $?
nofile "nothing typed into refused panes" "$tmp/recv-typed"
"$root/bin/compact-session" blank "Keep: x" >/dev/null 2>&1; check "compact-session refuses blank pane (exit 3)" 3 $?
nofile "nothing typed into blank pane" "$tmp/recv-blank"
"$root/bin/compact-session" prefix "Keep: x" >/dev/null 2>&1; check "compact-session exact session match (exit 2)" 2 $?
nofile "nothing typed into prefix-matched session" "$tmp/recv-prefix"
"$root/bin/compact-session" noctx "Keep: x" >/dev/null 2>&1; check "compact-session without ctx reading (exit 0)" 0 $?
sleep 1
check "compact-session without ctx reading sent /compact" "/compact Keep: x" "$(cat "$tmp/recv-noctx" 2>/dev/null)"
: > "$tmp/notadir"
CONTEXT_KIT_LOG_DIR=$tmp/notadir/log "$root/bin/compact-session" logfail "Keep: x" >"$tmp/cs-logfail.out" 2>"$tmp/cs-logfail.err"; check "compact-session log failure (exit 0)" 0 $?
check "compact-session log failure writes one line on stderr" 1 "$(wc -l < "$tmp/cs-logfail.err" | tr -d ' ')"
case $(cat "$tmp/cs-logfail.err") in *"could not write the log"*) ok "compact-session log failure warns on stderr" ;; *) bad "compact-session log failure stderr" "$(cat "$tmp/cs-logfail.err")" ;; esac
sleep 1
check "compact-session with log failure sent /compact once" "/compact Keep: x" "$(cat "$tmp/recv-logfail" 2>/dev/null)"
"$root/bin/compact-session" copymode "Keep: x" >/dev/null 2>&1; check "compact-session refuses copy-mode pane (exit 3)" 3 $?
nofile "nothing typed into copy-mode pane" "$tmp/recv-copymode"
"$root/bin/compact-session" multiline "$(printf 'Keep: a\nb')" >/dev/null 2>&1; check "compact-session multiline keep-list (exit 0)" 0 $?
sleep 1
check "compact-session sends multiline keep-list on one line" "/compact Keep: a b" "$(cat "$tmp/recv-multiline" 2>/dev/null)"
"$root/bin/compact-session" ctrlchars "$(printf 'Keep: a\tb\rc\033d')" >/dev/null 2>&1; check "compact-session control characters keep-list (exit 0)" 0 $?
sleep 1
check "compact-session sends control-character keep-list on one line" "/compact Keep: a b c d" "$(cat "$tmp/recv-ctrlchars" 2>/dev/null)"
"$root/bin/compact-session" boxtyped "Keep: x" >/dev/null 2>&1; check "compact-session refuses multiline typed text (exit 4)" 4 $?
nofile "nothing typed into boxtyped pane" "$tmp/recv-boxtyped"
twopane_first=$(ck_pane_id twopane)
twopane_active=$(ck_tmux twopane display-message -p -t "=main:" '#{pane_id}')
if [ -n "$twopane_first" ] && [ -n "$twopane_active" ] && [ "$twopane_first" != "$twopane_active" ]; then
	ok "ck_pane_id picks first pane, not active pane"
else
	bad "ck_pane_id picks first pane, not active pane" "first='$twopane_first' active='$twopane_active'"
fi
check "ctx reading uses first pane on two-pane session" 45 "$(ck_ctx twopane)"
"$root/bin/compact-session" twopane "Keep: x" >/dev/null 2>&1; check "compact-session on two-pane session (exit 0)" 0 $?
sleep 1
check "compact-session sent /compact to first pane" "/compact Keep: x" "$(cat "$tmp/recv-twopane" 2>/dev/null)"
nofile "nothing typed into active split pane" "$tmp/recv-twopane2"

# --- 3. sweep discovery, skip and dry run; ctx-watch ------------------------------------------
out=$(CONTEXT_KIT_DRY_RUN=1 CONTEXT_KIT_SKIP="dim" "$root/bin/compact-sweep")
case $out in *"idle: ctx 45%, idle, would compact"*) ok "sweep dry run finds idle session" ;; *) bad "sweep dry run" "$out" ;; esac
case $out in *"grey: ctx 45%, idle, would compact"*) ok "sweep treats grey suggestion as idle" ;; *) bad "sweep grey" "$out" ;; esac
case $out in *"typed: ctx 45%, typed, skipped"*) ok "sweep skips typed session" ;; *) bad "sweep typed" "$out" ;; esac
case $out in *"dim:"*) bad "sweep CONTEXT_KIT_SKIP" "$out" ;; *) ok "sweep honours CONTEXT_KIT_SKIP" ;; esac
CONTEXT_KIT_WARN_CTX=40 "$root/bin/ctx-watch" >/dev/null; check "ctx-watch exit 1 over threshold" 1 $?
"$root/bin/ctx-watch" >/dev/null; check "ctx-watch exit 0 under threshold" 0 $?
nofile "dry run types nothing" "$tmp/recv-idle"

# compact-boundary failure in an earlier session must fail the whole sweep.
mkdir -p "$tmp/fk/bin"
cp "$root/bin/compact-sweep" "$tmp/fk/bin/compact-sweep"
ln -s "$root/lib" "$tmp/fk/lib"
cat > "$tmp/fk/bin/compact-boundary" <<'EOF'
#!/usr/bin/env bash
printf 'ran %s\n' "$1"
[ "$1" = idle ] && exit 1
exit 0
EOF
chmod +x "$tmp/fk/bin/compact-boundary"
CONTEXT_KIT_MIN_CTX=20 CONTEXT_KIT_SESSIONS="idle grey" "$tmp/fk/bin/compact-sweep" >/dev/null 2>&1; check "sweep reports earlier compact-boundary failure" 1 $?
CONTEXT_KIT_MIN_CTX=20 CONTEXT_KIT_SESSIONS="grey" "$tmp/fk/bin/compact-sweep" >/dev/null 2>&1; check "sweep succeeds when compaction succeeds" 0 $?

# sweep skips sessions without a ctx reading and those below CONTEXT_KIT_MIN_CTX
out=$(CONTEXT_KIT_MIN_CTX=50 CONTEXT_KIT_SESSIONS="noctx idle" "$root/bin/compact-sweep" 2>&1); rc=$?
check "sweep with no-ctx and below-min sessions exits 0" 0 "$rc"
case $out in *"noctx: no ctx reading, skipped"*) ok "sweep reports session without ctx reading" ;; *) bad "sweep no-ctx" "$out" ;; esac
case $out in *"idle:"*) bad "sweep acted on session below minimum" "$out" ;; *) ok "sweep skips session below minimum" ;; esac
nofile "sweep below minimum types nothing" "$tmp/recv-idle"

# CONTEXT_KIT_DRY_RUN values: empty, 0, false, no, off are off; anything else is on
for v in "" 0 false no off FALSE; do
	out=$(CONTEXT_KIT_DRY_RUN=$v CONTEXT_KIT_MIN_CTX=20 CONTEXT_KIT_SESSIONS="grey" "$tmp/fk/bin/compact-sweep")
	check "sweep CONTEXT_KIT_DRY_RUN='${v}' runs compaction" "ran grey" "$out"
done
for v in 1 true maybe; do
	out=$(CONTEXT_KIT_DRY_RUN=$v CONTEXT_KIT_MIN_CTX=20 CONTEXT_KIT_SESSIONS="grey" "$tmp/fk/bin/compact-sweep")
	check "sweep CONTEXT_KIT_DRY_RUN='${v}' is dry run" "grey: ctx 45%, idle, would compact" "$out"
done

# missing tmux / wrong CONTEXT_KIT_TMUX vs working tmux with no sessions
mkdir -p "$tmp/emptysock"
CONTEXT_KIT_TMUX="env tmux" CONTEXT_KIT_SOCKET_DIR=$tmp/emptysock "$root/bin/compact-sweep" >/dev/null 2>&1; check "sweep with working tmux and no sessions exits 0" 0 $?
CONTEXT_KIT_TMUX="env tmux" CONTEXT_KIT_SOCKET_DIR=$tmp/emptysock "$root/bin/ctx-watch" >/dev/null 2>&1; check "ctx-watch with working tmux and no sessions exits 0" 0 $?
err=$(CONTEXT_KIT_TMUX="/no/such/tmux -L x" "$root/bin/compact-sweep" 2>&1 >/dev/null); check "sweep with bad CONTEXT_KIT_TMUX exits 2" 2 $?
case $err in *"tmux command not found"*) ok "sweep reports missing tmux on stderr" ;; *) bad "sweep missing tmux stderr" "$err" ;; esac
err=$(CONTEXT_KIT_TMUX="/no/such/tmux -L x" "$root/bin/ctx-watch" 2>&1 >/dev/null); check "ctx-watch with bad CONTEXT_KIT_TMUX exits 2" 2 $?
case $err in *"tmux command not found"*) ok "ctx-watch reports missing tmux on stderr" ;; *) bad "ctx-watch missing tmux stderr" "$err" ;; esac
err=$(CONTEXT_KIT_TMUX="/no/such/tmux -L x" "$root/bin/compact-session" idle "Keep: x" 2>&1 >/dev/null); check "compact-session with bad CONTEXT_KIT_TMUX exits 7" 7 $?
case $err in *"tmux command not found"*) ok "compact-session reports missing tmux on stderr" ;; *) bad "compact-session missing tmux stderr" "$err" ;; esac
err=$(CONTEXT_KIT_TMUX="/no/such/tmux -L x" "$root/bin/compact-boundary" idle 2>&1 >/dev/null); check "compact-boundary with bad CONTEXT_KIT_TMUX exits 5" 5 $?
case $err in *"tmux command not found"*) ok "compact-boundary reports missing tmux on stderr" ;; *) bad "compact-boundary missing tmux stderr" "$err" ;; esac
path_without "$tmp/notmux" tmux
PATH=$tmp/notmux "$root/bin/compact-sweep" >/dev/null 2>&1; check "sweep without tmux on PATH exits 2" 2 $?
PATH=$tmp/notmux "$root/bin/ctx-watch" >/dev/null 2>&1; check "ctx-watch without tmux on PATH exits 2" 2 $?

# unusual slugs (spaces, glob chars) and regex metacharacters in socket prefix
pane "a b*" "● Done.\n\n❯ $nb\n$status"
tmux -L 'ck.t[1]-x' -f /dev/null new-session -d -s main "sleep 60"
sleep 1
mkdir -p "$tmp/glob"
: > "$tmp/glob/bmatch"
: > "$tmp/glob/a bmatch"
out=$(cd "$tmp/glob" && CONTEXT_KIT_DRY_RUN=1 "$root/bin/compact-sweep")
case $'\n'"$out" in *$'\n'"a b*: ctx 45%, idle, would compact"*) ok "sweep finds slug with space and glob char" ;; *) bad "sweep unusual slug" "$out" ;; esac
case $out in *"bmatch"*) bad "sweep expanded glob in slug" "$out" ;; *) ok "sweep does not expand glob in slug" ;; esac
out=$(cd "$tmp/glob" && CONTEXT_KIT_WARN_CTX=40 "$root/bin/ctx-watch")
case $'\n'"$out" in *$'\n'"a b*: ctx 45% >= 40%, idle:"*) ok "ctx-watch finds slug with space and glob char" ;; *) bad "ctx-watch unusual slug" "$out" ;; esac
case $out in *"bmatch"*) bad "ctx-watch expanded glob in slug" "$out" ;; *) ok "ctx-watch does not expand glob in slug" ;; esac
# shellcheck disable=SC2030  # socket prefix is changed on purpose in this subshell only
check "ck_sessions strips regex metacharacters in prefix literally" "x" "$(CONTEXT_KIT_SOCKET_PREFIX='ck.t[1]-'; . "$root/lib/lib.sh"; ck_sessions)"
tmux -L "ckt-a b*" kill-server 2>/dev/null
tmux -L 'ck.t[1]-x' kill-server 2>/dev/null
rm -rf "$tmp/glob"

# CONTEXT_KIT_SOCKET_DIR overrides socket discovery (e.g. CONTEXT_KIT_TMUX running tmux as another user)
mkdir -p "$tmp/othertmp"
TMUX_TMPDIR=$tmp/othertmp tmux -L ckt-far -f /dev/null new-session -d -s main -x 120 -y 30 'sleep 300'
# shellcheck disable=SC2030  # overrides are on purpose in this subshell only
check "ck_sessions discovers sockets in CONTEXT_KIT_SOCKET_DIR" "far" "$(
	CONTEXT_KIT_TMUX="env TMUX_TMPDIR=$tmp/othertmp tmux"
	CONTEXT_KIT_SOCKET_DIR=$tmp/othertmp/tmux-$(id -u)
	. "$root/lib/lib.sh"
	ck_sessions
)"
out=$(
	CONTEXT_KIT_TMUX="env TMUX_TMPDIR=$tmp/othertmp tmux"
	. "$root/lib/lib.sh"
	ck_sessions
)
case $'\n'"$out"$'\n' in *$'\n'far$'\n'*) bad "ck_sessions ignores other socket dir without CONTEXT_KIT_SOCKET_DIR" "$out" ;; *) ok "ck_sessions ignores other socket dir without CONTEXT_KIT_SOCKET_DIR" ;; esac
TMUX_TMPDIR=$tmp/othertmp tmux -L ckt-far kill-server 2>/dev/null

# --- 4. compact-boundary end to end on a fake pane ---------------------------------------------
mkdir -p "$CONTEXT_KIT_KEEP_DIR"; echo "Keep: the test task." > "$CONTEXT_KIT_KEEP_DIR/idle.txt"
CONTEXT_KIT_MIN_CTX=50 "$root/bin/compact-boundary" grey "n1" >/dev/null; check "boundary below threshold exits 0" 0 $?
nofile "boundary below threshold types nothing" "$tmp/recv-grey"
out=$(CONTEXT_KIT_SETTLE_SLEEP=1 CONTEXT_KIT_POLL_SLEEP=1 "$root/bin/compact-boundary" idle "unit test" 2>&1); rc=$?
check "boundary exit 0" 0 $rc
check "boundary typed /compact with keep-list and note" "/compact Keep: the test task. Note: unit test" "$(cat "$tmp/recv-idle" 2>/dev/null)"
case $out in *"compaction done: 45% -> 8%"*) ok "boundary logs ctx before and after" ;; *) bad "boundary log" "$out" ;; esac
CONTEXT_KIT_TRIES=2 CONTEXT_KIT_RETRY_SLEEP=1 "$root/bin/compact-boundary" spinner >/dev/null 2>&1; check "boundary gives up on busy session (exit 1)" 1 $?
n=$(wc -l < "$tmp/recv-noctx")
out=$("$root/bin/compact-boundary" noctx "n2" 2>&1); rc=$?
check "boundary without ctx reading (exit 2)" 2 "$rc"
case $out in *"no 'ctx NN%' in the pane"*) ok "boundary logs missing ctx reading" ;; *) bad "boundary missing ctx log" "$out" ;; esac
check "boundary without ctx reading types nothing" "$n" "$(wc -l < "$tmp/recv-noctx")"
echo "Keep: the generic list." > "$CONTEXT_KIT_KEEP_DIR/_generic.txt"
out=$(CONTEXT_KIT_SETTLE_SLEEP=1 CONTEXT_KIT_POLL_SLEEP=1 "$root/bin/compact-boundary" genkeep "g1" 2>&1); rc=$?
check "boundary with generic keep-list exit 0" 0 "$rc"
check "boundary falls back to the generic keep-list" "/compact Keep: the generic list. Note: g1" "$(cat "$tmp/recv-genkeep" 2>/dev/null)"
rm -f "$CONTEXT_KIT_KEEP_DIR/_generic.txt"

pane longkeep "● Done.\n\n❯ $nb\n$status"
pane stuck    "● Done.\n\n❯ $nb\n\n  Opus | work | ctx 46%\n"
pane risen    "● Done.\n\n❯ $nb\n\n  Opus | work | ctx 44%\n"
pane already  "● Done.\n\n❯ $nb\n$status"
pane race     "● Done.\n\n❯ $nb\n$status"
pane stale    "● Done.\n\n❯ $nb\n$status"
pane lockfail "● Done.\n\n❯ $nb\n$status"
pane blogfail        "● Done.\n\n❯ $nb\n$status"
pane sweepblog       "● Done.\n\n❯ $nb\n$status"
pane busythen        "✻ Leavening… (12s · esc to interrupt)\n\n❯ $nb\n$status"
pane stillcompacting "● Done.\n\n❯ $nb\n$status"
pane noctxafter      "● Done.\n\n❯ $nb\n$status"
sleep 1
printf 'x%.0s' {1..795} > "$CONTEXT_KIT_KEEP_DIR/longkeep.txt"
t0=$SECONDS
out=$(CONTEXT_KIT_TRIES=3 CONTEXT_KIT_RETRY_SLEEP=5 "$root/bin/compact-boundary" longkeep "too long" 2>&1); rc=$?
elapsed=$((SECONDS - t0))
check "boundary stops on permanent compact-session error (exit 3)" 3 "$rc"
nofile "boundary permanent error types nothing" "$tmp/recv-longkeep"
if [ "$elapsed" -lt 5 ]; then ok "boundary permanent error finishes without retrying (${elapsed}s)"; else bad "boundary permanent error retried" "took ${elapsed}s"; fi
case $out in *"compact-session failed (exit 5)"*) ok "boundary logs permanent error" ;; *) bad "boundary permanent error log" "$out" ;; esac

out=$(CONTEXT_KIT_SETTLE_SLEEP=1 CONTEXT_KIT_POLL_SLEEP=1 "$root/bin/compact-boundary" stuck "no change" 2>&1); rc=$?
check "boundary unconfirmed compaction (exit 4)" 4 "$rc"
case $out in *"NOT confirmed"*"ctx unchanged"*) ok "boundary logs unconfirmed compaction" ;; *) bad "boundary unconfirmed log" "$out" ;; esac

out=$(CONTEXT_KIT_SETTLE_SLEEP=1 CONTEXT_KIT_POLL_SLEEP=1 "$root/bin/compact-boundary" risen "rose" 2>&1); rc=$?
check "boundary rising ctx is not confirmed (exit 4)" 4 "$rc"
case $out in *"NOT confirmed"*"ctx rose to 52%"*) ok "boundary logs rising ctx as unconfirmed" ;; *) bad "boundary rising ctx log" "$out" ;; esac

CONTEXT_KIT_LOG_DIR=$tmp/notadir/log CONTEXT_KIT_MIN_CTX=50 "$root/bin/compact-boundary" grey "below" >"$tmp/b-log0.out" 2>"$tmp/b-log0.err"; rc=$?
check "boundary below threshold with unwritable log exits 0" 0 "$rc"
check "boundary unwritable log writes one line on stderr" 1 "$(wc -l < "$tmp/b-log0.err" | tr -d ' ')"

CONTEXT_KIT_LOG_DIR=$tmp/notadir/log CONTEXT_KIT_SETTLE_SLEEP=1 CONTEXT_KIT_POLL_SLEEP=1 "$root/bin/compact-boundary" blogfail "log" >"$tmp/b-log.out" 2>"$tmp/b-log.err"; rc=$?
check "boundary finished compaction with unwritable log exits 0" 0 "$rc"
case $(cat "$tmp/b-log.out") in *"compaction done: 45% -> 8%"*) ok "boundary unwritable log still prints completion" ;; *) bad "boundary unwritable log stdout" "$(cat "$tmp/b-log.out")" ;; esac
case $(cat "$tmp/b-log.err") in *"could not write the log"*) ok "boundary unwritable log warns on stderr" ;; *) bad "boundary unwritable log stderr" "$(cat "$tmp/b-log.err")" ;; esac

CONTEXT_KIT_LOG_DIR=$tmp/notadir/log CONTEXT_KIT_SESSIONS="sweepblog" CONTEXT_KIT_SETTLE_SLEEP=1 CONTEXT_KIT_POLL_SLEEP=1 "$root/bin/compact-sweep" >/dev/null 2>&1
check "sweep with unwritable log exits 0" 0 $?

CONTEXT_KIT_TRIES=6 CONTEXT_KIT_RETRY_SLEEP=1 CONTEXT_KIT_SETTLE_SLEEP=1 CONTEXT_KIT_POLL_SLEEP=1 "$root/bin/compact-boundary" busythen "after busy" >"$tmp/busythen.out" 2>&1 &
btpid=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do
	grep -q 'is busy' "$tmp/busythen.out" 2>/dev/null && break
	sleep 0.1
done
tmux -L "ckt-busythen" respawn-pane -k -t "=main:" \
	-e "CK_SCREEN=● Done.\n\n❯ $nb\n$status" "$tmp/fake.sh 'busythen' \"\$CK_SCREEN\" '$tmp/recv-busythen'"
wait "$btpid"; btrc=$?
check "boundary busy first then idle exits 0" 0 "$btrc"
case $(cat "$tmp/busythen.out") in *"is busy"*"compaction done: 45% -> 8%"*) ok "boundary retried busy session and compacted" ;; *) bad "boundary busy then idle" "$(cat "$tmp/busythen.out")" ;; esac

out=$(CONTEXT_KIT_SETTLE_SLEEP=1 CONTEXT_KIT_POLL_SLEEP=0 "$root/bin/compact-boundary" stillcompacting "hung" 2>&1); rc=$?
check "boundary still compacting exits 4" 4 "$rc"
case $out in *"NOT confirmed"*"still compacting"*) ok "boundary logs still compacting" ;; *) bad "boundary still compacting log" "$out" ;; esac

out=$(CONTEXT_KIT_SETTLE_SLEEP=2 CONTEXT_KIT_POLL_SLEEP=0 "$root/bin/compact-boundary" noctxafter "gone" 2>&1); rc=$?
check "boundary missing ctx afterwards exits 4" 4 "$rc"
case $out in *"NOT confirmed"*"no ctx reading afterwards"*) ok "boundary logs missing ctx afterwards" ;; *) bad "boundary missing ctx afterwards log" "$out" ;; esac

# --- 4b. concurrency, re-reading ctx, and locks ----------------------------------------------
already_lock=$(ck_lock_path already)
CONTEXT_KIT_SETTLE_SLEEP=1 CONTEXT_KIT_POLL_SLEEP=1 "$root/bin/compact-boundary" already "first" >"$tmp/already1.out" 2>&1 &
p1=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
	[ -s "$already_lock" ] && break
	sleep 0.1
done
out2=$(CONTEXT_KIT_TRIES=6 CONTEXT_KIT_RETRY_SLEEP=2 CONTEXT_KIT_SETTLE_SLEEP=1 CONTEXT_KIT_POLL_SLEEP=1 "$root/bin/compact-boundary" already "second" 2>&1); rc2=$?
wait "$p1"; rc1=$?
check "boundary first caller compacts (exit 0)" 0 "$rc1"
check "boundary second caller exits 0 when already compacted" 0 "$rc2"
check "already-compacted session receives only one /compact" 1 "$(wc -l < "$tmp/recv-already" | tr -d ' ')"
case $out2 in *"below 20%, no compaction"*) ok "second caller re-reads ctx and skips compaction" ;; *) bad "second caller log" "$out2" ;; esac

"$root/bin/compact-session" race "Keep: one" >"$tmp/race1.out" 2>"$tmp/race1.err" &
p1=$!
"$root/bin/compact-session" race "Keep: two" >"$tmp/race2.out" 2>"$tmp/race2.err" &
p2=$!
wait "$p1"; r1=$?
wait "$p2"; r2=$?
sleep 1
if { [ "$r1" -eq 0 ] && [ "$r2" -eq 3 ]; } || { [ "$r1" -eq 3 ] && [ "$r2" -eq 0 ]; }; then
	ok "two concurrent compact-session: one succeeds (0), one locked (3)"
else
	bad "two concurrent compact-session exit codes" "got $r1 and $r2"
fi
check "two concurrent compact-session send only one /compact" 1 "$(wc -l < "$tmp/recv-race" | tr -d ' ')"
if [ "$r1" -eq 3 ]; then err_lines=$(wc -l < "$tmp/race1.err" | tr -d ' '); else err_lines=$(wc -l < "$tmp/race2.err" | tr -d ' '); fi
check "locked compact-session writes one line to stderr" 1 "$err_lines"

# many callers at once, with and without a dead owner's lock: never two inside at the same time
cat > "$tmp/holder.sh" <<'EOF'
. "$1/lib/lib.sh"
ck_lock_acquire "$2" 2>/dev/null || exit 0
printf 'in\n' >> "$3"
if (set -C; : > "$3.inside") 2>/dev/null; then sleep 0.2; rm -f "$3.inside"; else printf 'overlap\n' >> "$3"; fi
ck_lock_release
EOF
( : ) &
dead_pid=$!
wait "$dead_pid"
: > "$tmp/holders"
for round in 1 2 3 4 5 6 7 8 9 10 11 12; do
	if [ $((round % 2)) = 0 ]; then printf '%s\n' "$dead_pid" > "$(ck_lock_path "crowd$round")"; fi
	for _ in 1 2 3 4 5 6; do bash "$tmp/holder.sh" "$root" "crowd$round" "$tmp/holders" & done
	wait
done
check "lock: never two holders at once" 0 "$(grep -c overlap "$tmp/holders")"
if [ "$(grep -c in "$tmp/holders")" -ge 12 ]; then ok "lock: every round had a holder"; else bad "lock rounds" "$(grep -c in "$tmp/holders") of 12"; fi

stale_lock=$(ck_lock_path stale)
printf '%s\n' "$dead_pid" > "$stale_lock"
"$root/bin/compact-session" stale "Keep: stale" >/dev/null 2>&1; check "compact-session takes over stale lock (exit 0)" 0 $?
sleep 1
check "compact-session after stale takeover sent /compact" "/compact Keep: stale" "$(cat "$tmp/recv-stale" 2>/dev/null)"
if [ -e "$stale_lock" ]; then bad "lock removed after compact-session" "$stale_lock remains"; else ok "lock removed after compact-session"; fi

err=$(CONTEXT_KIT_LOCK_DIR=$tmp/notadir/lock "$root/bin/compact-session" lockfail "Keep: x" 2>&1 >/dev/null); rc=$?
check "compact-session refuses unwritable lock dir (exit 6)" 6 "$rc"
case $err in *"cannot create lock"*) ok "compact-session reports unwritable lock dir" ;; *) bad "lock dir error" "$err" ;; esac
nofile "nothing typed when lock dir fails" "$tmp/recv-lockfail"
CONTEXT_KIT_LOCK_DIR=$tmp/notadir/lock "$root/bin/compact-boundary" lockfail "n" >/dev/null 2>&1; check "compact-boundary refuses unwritable lock dir (exit 3)" 3 $?
nofile "boundary types nothing when lock dir fails" "$tmp/recv-lockfail"

sig_lock=$(ck_lock_path lockfail)
CONTEXT_KIT_CONFIRM_SLEEP=10 "$root/bin/compact-session" lockfail "Keep: sig" >/dev/null 2>&1 &
spid=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
	[ -s "$sig_lock" ] && break
	sleep 0.1
done
kill -TERM "$spid" 2>/dev/null || true
wait "$spid" 2>/dev/null || true
if [ -e "$sig_lock" ]; then bad "lock removed on SIGTERM" "$sig_lock remains"; else ok "lock removed on SIGTERM"; fi
nofile "nothing typed after SIGTERM during confirm pause" "$tmp/recv-lockfail"

# PID reuse and start-time checks on locks
sleep 60 &
live_pid=$!
live_start=$(ck_pid_start "$live_pid")
if [ -n "$live_start" ]; then ok "start time of a process is readable"; else bad "start time of a process is readable" "empty"; fi
check "start time doesn't depend on the time zone" "$(TZ=UTC0 ck_pid_start "$live_pid")" "$(TZ=EST5 ck_pid_start "$live_pid")"
case $live_start in ticks*)   # Linux: the name in /proc/PID/stat may hold spaces and parentheses
	cp "$BASH" "$tmp/a) b (c"
	"$tmp/a) b (c" -c 'kill -STOP $$' &
	odd_pid=$!
	sleep 0.3
	check "start time of a process with parentheses in its name" "ticks $(sed 's/.*) //' "/proc/$odd_pid/stat" | cut -d' ' -f20)" "$(ck_pid_start "$odd_pid")"
	case $(cat "/proc/$odd_pid/stat") in *"(a) b (c)"*) ok "that process has the odd name" ;; *) bad "that process has the odd name" "$(cat "/proc/$odd_pid/stat")" ;; esac
	kill -KILL "$odd_pid" 2>/dev/null || true
	wait "$odd_pid" 2>/dev/null || true ;;
esac
reuse_wrong=$(ck_lock_path reuse_wrong)
printf '%s %s9\n' "$live_pid" "$live_start" > "$reuse_wrong"
(ck_lock_acquire reuse_wrong 2>/dev/null; rc=$?; ck_lock_release; exit "$rc")
check "lock with living PID and wrong start time is taken over" 0 $?
reuse_right=$(ck_lock_path reuse_right)
printf '%s %s\n' "$live_pid" "$live_start" > "$reuse_right"
(ck_lock_acquire reuse_right 2>/dev/null; rc=$?; ck_lock_release; exit "$rc")
check "lock with living PID and right start time is held" 1 $?
rm -f "$reuse_right"
reuse_pidonly=$(ck_lock_path reuse_pidonly)
printf '%s\n' "$live_pid" > "$reuse_pidonly"
(ck_lock_acquire reuse_pidonly 2>/dev/null; rc=$?; ck_lock_release; exit "$rc")
check "lock with living PID only is held" 1 $?
rm -f "$reuse_pidonly"
reuse_nops=$(ck_lock_path reuse_nops)
printf '%s %s\n' "$live_pid" "Thu Jan  1 00:00:00 1970" > "$reuse_nops"
(ck_pid_start() { return 1; }; ck_lock_acquire reuse_nops 2>/dev/null; rc=$?; ck_lock_release; exit "$rc")
check "lock falls back to PID alone when start time is unreadable" 1 $?
rm -f "$reuse_nops"
kill "$live_pid" 2>/dev/null || true
wait "$live_pid" 2>/dev/null || true

leftover=$(find "$CONTEXT_KIT_LOCK_DIR" -maxdepth 1 -name '*.lock*' 2>/dev/null)
check "no locks left behind in lock dir" "" "$leftover"

# --- 5. hooks ------------------------------------------------------------------------------
export CONTEXT_KIT_STATE_DIR=$tmp/state
mkdir -p "$tmp/w" && cd "$tmp/w" || exit 1
out=$(echo '{"session_id":"abc/1","trigger":"auto"}' | "$root/hooks/pre-compact.sh"); check "pre-compact exit 0" 0 $?
case $out in *"notes file (NOTES.md)"*) ok "pre-compact prints summary instructions" ;; *) bad "pre-compact stdout" "$out" ;; esac
if [ -s "$tmp/state/last-compaction-abc_1" ]; then ok "pre-compact writes marker (safe id)"; else bad "pre-compact marker" "missing"; fi
out=$(echo '{"session_id":"abc/1","source":"compact"}' | "$root/hooks/session-start.sh")
case $out in *"just compacted"*"Compaction record:"*"(auto)"*"does not exist yet"*) ok "session-start after compact" ;; *) bad "session-start compact" "$out" ;; esac
if [ -e "$tmp/state/last-compaction-abc_1" ]; then bad "session-start removes compact marker" "marker remains"; else ok "session-start removes compact marker"; fi
out=$(echo '{"session_id":"abc/1","source":"compact"}' | "$root/hooks/session-start.sh")
case $out in *"Compaction record:"*) bad "session-start does not repeat compact record" "$out" ;; *) ok "session-start does not repeat compact record" ;; esac
echo '{"session_id":"rw1","trigger":"auto"}' | "$root/hooks/pre-compact.sh" >/dev/null
echo '{"session_id":"rw1","trigger":"manual"}' | "$root/hooks/pre-compact.sh" >/dev/null
check "pre-compact rewrites the marker (one line)" 1 "$(wc -l < "$tmp/state/last-compaction-rw1")"
case $(cat "$tmp/state/last-compaction-rw1") in *"(manual)") ok "pre-compact marker holds the latest trigger" ;; *) bad "pre-compact marker rewrite" "$(cat "$tmp/state/last-compaction-rw1")" ;; esac
check "pre-compact logs both compactions" 2 "$(grep -c ' rw1 compaction ' "$tmp/state/compactions.log")"
rm -f "$tmp/state/last-compaction-rw1"
echo notes > NOTES.md
out=$(echo '{"session_id":"x","source":"resume"}' | CONTEXT_KIT_TRACKER_HINT="call my-items" CONTEXT_KIT_TRACKER_CMD="echo W-1 do it" "$root/hooks/session-start.sh")
case $out in *"resumed"*"Read your notes file first: NOTES.md"*"Then: call my-items"*"W-1 do it"*) ok "session-start resume with tracker" ;; *) bad "session-start resume" "$out" ;; esac
out=$(echo 'not json' | "$root/hooks/session-start.sh"); check "session-start survives bad input" 0 $?

# pre-compact with an unwritable state folder still prints instructions and exits 0
out=$(echo '{"session_id":"ro1","trigger":"auto"}' | CONTEXT_KIT_STATE_DIR=$tmp/notadir/state "$root/hooks/pre-compact.sh"); rc=$?
check "pre-compact with unwritable state dir exits 0" 0 "$rc"
case $out in *"notes file (NOTES.md)"*) ok "pre-compact with unwritable state dir prints instructions" ;; *) bad "pre-compact unwritable state dir" "$out" ;; esac

# hooks without jq, including tabs, CR and line breaks around the colon
path_without "$tmp/nojq" jq
out=$(printf '{\n  "session_id"\t:\r\n  "nojq/1",\n  "trigger"\n  :\n  "auto"\n}\n' | PATH=$tmp/nojq "$root/hooks/pre-compact.sh"); rc=$?
check "pre-compact without jq exits 0" 0 "$rc"
case $(cat "$tmp/state/last-compaction-nojq_1" 2>/dev/null) in *"(auto)") ok "pre-compact without jq parses whitespace and line breaks" ;; *) bad "pre-compact without jq marker" "$(cat "$tmp/state/last-compaction-nojq_1" 2>/dev/null)" ;; esac
out=$(printf '{\n  "session_id" :\t"nojq/1",\n  "source"\n:\n  "compact"\n}\n' | PATH=$tmp/nojq "$root/hooks/session-start.sh"); rc=$?
check "session-start without jq exits 0" 0 "$rc"
case $out in *"just compacted"*"Compaction record:"*"(auto)"*) ok "session-start without jq parses whitespace and line breaks" ;; *) bad "session-start without jq" "$out" ;; esac

# session-start tracker without timeout, with gtimeout, and on failure/timeout
path_without "$tmp/notimeout" timeout gtimeout
out=$(echo '{"session_id":"x","source":"resume"}' | PATH=$tmp/notimeout CONTEXT_KIT_TRACKER_CMD="echo T-1 ok" "$root/hooks/session-start.sh"); rc=$?
check "session-start without timeout exits 0" 0 "$rc"
case $out in *"Open items from the tracker:"*"T-1 ok"*) ok "session-start without timeout runs tracker" ;; *) bad "session-start without timeout" "$out" ;; esac
case $out in *"not found"*) bad "session-start without timeout leaked shell error" "$out" ;; *) ok "session-start without timeout emits no shell error" ;; esac

out=$(echo '{"session_id":"x","source":"resume"}' | PATH=$tmp/notimeout CONTEXT_KIT_TRACKER_CMD="echo secret-err >&2; exit 2" "$root/hooks/session-start.sh"); rc=$?
check "session-start failing tracker exits 0" 0 "$rc"
case $out in *"Tracker command failed (exit 2)."*) ok "session-start reports failing tracker in one line" ;; *) bad "session-start failing tracker" "$out" ;; esac
out=$(echo '{"session_id":"x","source":"resume"}' | PATH=$tmp/notimeout CONTEXT_KIT_TRACKER_CMD="echo P-1 open; exit 1" "$root/hooks/session-start.sh")
case $out in *"P-1 open"*"Tracker command failed (exit 1)."*) ok "session-start shows what a failing tracker printed" ;; *) bad "session-start failing tracker output" "$out" ;; esac
out=$(echo '{"session_id":"x","source":"resume"}' | PATH=$tmp/notimeout CONTEXT_KIT_TRACKER_CMD="echo secret-err >&2; exit 2" "$root/hooks/session-start.sh")
case $out in *"secret-err"*) bad "session-start leaked tracker stderr" "$out" ;; *) ok "session-start drops tracker stderr" ;; esac

mkdir -p "$tmp/gtimeoutbin"
printf '#!/usr/bin/env bash\n: > "%s/gtimeout-used"\nshift\n"$@"\n' "$tmp" > "$tmp/gtimeoutbin/gtimeout"
chmod +x "$tmp/gtimeoutbin/gtimeout"
out=$(echo '{"session_id":"x","source":"resume"}' | PATH=$tmp/gtimeoutbin:$tmp/notimeout CONTEXT_KIT_TRACKER_CMD="echo G-1 ok" "$root/hooks/session-start.sh"); rc=$?
check "session-start with gtimeout exits 0" 0 "$rc"
case $out in *"Open items from the tracker:"*"G-1 ok"*) ok "session-start runs tracker via gtimeout" ;; *) bad "session-start gtimeout" "$out" ;; esac
if [ -e "$tmp/gtimeout-used" ]; then ok "session-start picked gtimeout when timeout is absent"; else bad "session-start picked gtimeout" "gtimeout was not called"; fi

printf '#!/usr/bin/env bash\nexit 124\n' > "$tmp/gtimeoutbin/gtimeout"
out=$(echo '{"session_id":"x","source":"resume"}' | PATH=$tmp/gtimeoutbin:$tmp/notimeout CONTEXT_KIT_TRACKER_CMD="echo slow" "$root/hooks/session-start.sh"); rc=$?
check "session-start timed-out tracker exits 0" 0 "$rc"
case $out in *"Tracker command timed out"*) ok "session-start reports timed-out tracker in one line" ;; *) bad "session-start timeout" "$out" ;; esac

cd "$root" || exit 1

# --- 6. status line --------------------------------------------------------------------------
out=$(echo '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/a/b/proj"},"context_window":{"used_percentage":42.7}}' | "$root/bin/statusline.sh")
check "statusline" "Opus | proj | ctx 42%" "$out"
out=$(echo '{"model":{"display_name":"Opus"},"cwd":"/x","context_window":{"used_percentage":null}}' | "$root/bin/statusline.sh")
check "statusline before first reading" "Opus | x | ctx ?" "$out"
out=$(echo 'not json' | "$root/bin/statusline.sh")
check "statusline non-JSON" "ctx ?" "$out"
out=$(printf '' | "$root/bin/statusline.sh")
check "statusline empty input" "ctx ?" "$out"
out=$(echo '{"model":{"display_name":"Opus"},"cwd":"/x","context_window":{"used_percentage":10}}' | PATH=$tmp/nojq "$root/bin/statusline.sh")
check "statusline without jq" "ctx ? (jq missing)" "$out"

# --- 7. session-run with a fake claude --------------------------------------------------------
mkdir -p "$tmp/fakebin" "$tmp/sessions" "$tmp/proj" "$tmp/cfg"
printf '#!/bin/sh\necho "$@"\n' > "$tmp/fakebin/claude"; chmod +x "$tmp/fakebin/claude"
id=11111111-2222-4333-8444-555555555555
printf 'DIR=%s\nSESSION_ID=%s\nMODEL=opus\nEXTRA_ARGS="--permission-mode acceptEdits"\n' "$tmp/proj" "$id" > "$tmp/sessions/w1.env"
run() { PATH=$tmp/fakebin:$PATH CONTEXT_KIT_SESSION_DIR=$tmp/sessions CLAUDE_CONFIG_DIR=$tmp/cfg "$root/bin/session-run" "$@"; }
check "session-run first start" "--session-id $id --name w1 --model opus --permission-mode acceptEdits" "$(run w1)"
proj=$tmp/cfg/projects/$(cd "$tmp/proj" && pwd -P | tr '/.' '--'); mkdir -p "$proj"; : > "$proj/$id.jsonl"
check "session-run resume" "--resume $id --name w1 --model opus --permission-mode acceptEdits" "$(run w1)"
mkdir -p "$tmp/realproj"
ln -s "$tmp/realproj" "$tmp/linkproj"
real_phys=$(cd "$tmp/realproj" && pwd -P)
sym_proj=$tmp/cfg/projects/$(printf '%s' "$real_phys" | tr '/.' '--'); mkdir -p "$sym_proj"; : > "$sym_proj/$id.jsonl"
printf 'DIR=%s\nSESSION_ID=%s\n' "$tmp/linkproj" "$id" > "$tmp/sessions/wsym.env"
check "session-run resumes through symlinked DIR" "--resume $id --name wsym" "$(run wsym)"
run nosuch >/dev/null 2>&1; check "session-run missing env file (exit 1)" 1 $?
printf 'DIR=\nSESSION_ID=%s\n' "$id" > "$tmp/sessions/w3.env"
run w3 >/dev/null 2>&1; check "session-run empty DIR (exit 1)" 1 $?
printf 'DIR=%s\nSESSION_ID=%s\n' "$tmp/sessions/no-such-dir" "$id" > "$tmp/sessions/w3.env"
run w3 >/dev/null 2>&1; check "session-run nonexistent DIR (exit 1)" 1 $?

: > "$tmp/proj/Bash(gitx)"
printf 'DIR=%s\nSESSION_ID=%s\nMODEL=opus\nEXTRA_ARGS="--allowedTools Bash(git*)"\n' "$tmp/proj" "$id" > "$tmp/sessions/w4.env"
check "session-run EXTRA_ARGS does not expand globs" "--resume $id --name w4 --model opus --allowedTools Bash(git*)" "$(run w4)"
printf 'DIR=%s\nSESSION_ID=%s\nMODEL=opus\nEXTRA_ARGS="--permission-mode default\n--disallowedTools Bash(rm*)"\n' "$tmp/proj" "$id" > "$tmp/sessions/w5.env"
check "session-run EXTRA_ARGS preserves multiple lines" "--resume $id --name w5 --model opus --permission-mode default --disallowedTools Bash(rm*)" "$(run w5)"
rm "$tmp/proj/Bash(gitx)"

upper_id=AABBCCDD-EEFF-4012-ABCD-1234567890AB
printf 'DIR=%s\nSESSION_ID=%s\nMODEL=opus\nEXTRA_ARGS="--permission-mode acceptEdits"\n' "$tmp/proj" "$upper_id" > "$tmp/sessions/w2.env"
check "session-run accepts uppercase UUID unchanged" "--session-id $upper_id --name w2 --model opus --permission-mode acceptEdits" "$(run w2)"
printf 'DIR=%s\nSESSION_ID=%s\nMODEL=opus\nEXTRA_ARGS="--permission-mode acceptEdits"\n' "$tmp/proj" "0----" > "$tmp/sessions/w2.env"
run w2 >/dev/null 2>&1; check "session-run rejects malformed UUID (exit 1)" 1 $?
printf 'DIR=%s\nSESSION_ID=%s\nMODEL=opus\nEXTRA_ARGS="--permission-mode acceptEdits"\n' "$tmp/proj" "${id}x" > "$tmp/sessions/w2.env"
run w2 >/dev/null 2>&1; check "session-run rejects trailing UUID character (exit 1)" 1 $?

# --- 8. --help -------------------------------------------------------------------------------
for s in compact-boundary compact-session compact-sweep ctx-watch session-run; do
	out=$("$root/bin/$s" --help); rc=$?
	case $rc:$out in
	0:*"$s"*) ok "$s --help exits 0 and names the script" ;;
	*) bad "$s --help" "exit $rc: $out" ;;
	esac
done

echo "passed $pass, failed $fail"
[ "$fail" = 0 ]
