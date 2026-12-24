#!/usr/bin/env bash
# tests/panes.sh: check ck_state and ck_ctx on captured pane screens under tests/panes/.
# Needs no tmux: overrides ck_pane_raw to print each fixture file.
set -u
export LC_ALL=C.UTF-8
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
panes=$root/tests/panes
# shellcheck source=../lib/lib.sh
. "$root/lib/lib.sh"

ck_pane_raw() {
	cat "$panes/$1.pane"
}
ck_pane_in_mode() {
	echo 0
}

pass=0
fail=0
ok()  { pass=$((pass + 1)); printf 'ok    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL  %s: %s\n' "$1" "$2"; }

check_pane() { # check_pane NAME EXPECTED_STATE EXPECTED_CTX
	local name=$1 want_state=$2 want_ctx=$3 got_state got_ctx
	got_state=$(set -euo pipefail; ck_state "$name" %0)
	if [ "$got_state" = "$want_state" ]; then
		ok "pane $name state ($want_state)"
	else
		bad "pane $name state" "expected '$want_state', got '$got_state'"
	fi
	got_ctx=$(set -euo pipefail; ck_ctx "$name" %0)
	if [ "$got_ctx" = "$want_ctx" ]; then
		ok "pane $name ctx (${want_ctx:-none})"
	else
		bad "pane $name ctx" "expected '$want_ctx', got '$got_ctx'"
	fi
}

check_pane idle                 idle  45
check_pane suggestion-one-span  idle  45
check_pane suggestion-words     idle  45
check_pane suggestion-ctx       idle  45
check_pane suggestion-esc       idle  45
check_pane typed                typed 45
check_pane typed-grey           typed 45
check_pane typed-two-lines      typed 45
check_pane running-grey-prompt  busy  45
check_pane running-spinner-only busy  45
check_pane running-esc-only     busy  45
check_pane ctx-two-spans        idle  45
check_pane ctx-in-conversation  idle  ""
check_pane permission-no-prompt busy  45
check_pane permission-below-prompt busy 45
check_pane earlier-user-message busy  45
check_pane box-named            idle  45
check_pane old-dim              idle  45
check_pane blank                busy  ""
check_pane ctx-over-100         idle  ""
check_pane grey-prompt-only     busy  45

got_state=$(set -euo pipefail; ck_pane_in_mode() { echo 1; }; ck_state idle %0)
if [ "$got_state" = busy ]; then
	ok "pane idle in copy mode (busy)"
else
	bad "pane idle in copy mode" "expected 'busy', got '$got_state'"
fi
got_state=$(set -euo pipefail; ck_pane_in_mode() { return 1; }; ck_state idle %0)
if [ "$got_state" = busy ]; then
	ok "pane idle with unreadable pane_in_mode (busy)"
else
	bad "pane idle unreadable pane_in_mode" "expected 'busy', got '$got_state'"
fi

echo "passed $pass, failed $fail"
[ "$fail" = 0 ]
