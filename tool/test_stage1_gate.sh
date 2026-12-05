#!/bin/sh
# TDD harness for the stage-1 visual-gate hard gate, tool/stage1_gate.sh
# (issue #140). Builds a disposable git repo per case (stub capture trees
# with 1-byte PNG stand-ins — the gate checks names and sizes, not pixels)
# and runs the gate the way the stage-1 executor and the orchestrator do.
# The final case pins the real #138 reference folder as the passing
# acceptance demo. Exits non-zero on any failing case.
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
gate="$root/tool/stage1_gate.sh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/stage1-gate-test.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT INT TERM
case_n=0
fails=0

[ -f "$gate" ] || { echo "FAIL: $gate missing (implement the gate first)"; exit 1; }

report() { # report <ok|fail-word> <case description> [message]
	[ "$1" = ok ] && { echo "PASS: $2"; return 0; }
	echo "FAIL: $2${3:+ — $3}"; fails=$((fails + 1)); return 1
}

run_gate() { # run_gate <workdir> <folder> [scenario ...]: rc in $rc, output in $out
	wd=$1
	shift
	(cd "$wd" && sh "$gate" "$@" >"$tmp/out" 2>&1)
	rc=$?
	out=$(cat "$tmp/out")
}

new_repo() { # new_repo: fresh repo whose .gitignore covers captures/
	case_n=$((case_n + 1))
	r="$tmp/repo$case_n"
	git init -q "$r" || exit 1
	printf 'captures/\n' > "$r/.gitignore"
	mkdir -p "$r/captures"
}

png() { printf 'png' > "$r/captures/$1"; }

# Case 1: empty gitignored folder -> FAIL (no sheet-*.png).
new_repo
run_gate "$r" captures
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -Fq "no sheet"; then
	report ok "case 1: empty folder fails on missing sheet"
else
	report fail "case 1: empty folder fails on missing sheet" "exit $rc: $out"
fi

# Case 2: sheet + captures but NOT gitignored -> FAIL (gitignore check).
new_repo
mkdir -p "$r/plain"
png2() { printf 'png' > "$r/plain/$1"; }
png2 classic-light-notes-before.png
png2 sheet-notes.png
run_gate "$r" plain
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -Fq "not gitignored"; then
	report ok "case 2: unignored folder fails the gitignore check"
else
	report fail "case 2: unignored folder fails the gitignore check" "exit $rc: $out"
fi

# Case 3: a declared scenario with no non-sheet PNG -> FAIL naming it.
new_repo
png classic-light-notes-before.png
png sheet-notes.png
run_gate "$r" captures occupancy
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -Fq "occupancy"; then
	report ok "case 3: declared scenario without captures fails"
else
	report fail "case 3: declared scenario without captures fails" "exit $rc: $out"
fi

# Case 4: any 0-byte file in the folder -> FAIL (not just empty PNGs).
new_repo
png classic-light-notes-before.png
png sheet-notes.png
: > "$r/captures/stray.txt"
run_gate "$r" captures notes
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -Fq "empty file"; then
	report ok "case 4: zero-byte artifact fails the gate"
else
	report fail "case 4: zero-byte artifact fails the gate" "exit $rc: $out"
fi

# Case 5: happy stub passes with and without scenario args; no args at
# all is usage exit 2.
new_repo
png classic-light-notes-before.png
png sticker-dark-notes-after-mock.png
png sheet-notes.png
png sheet-all.png
run_gate "$r" captures notes
[ "$rc" -eq 0 ] && report ok "case 5: happy stub passes with a scenario" \
	|| report fail "case 5: happy stub passes with a scenario" "exit $rc: $out"
run_gate "$r" captures
[ "$rc" -eq 0 ] && report ok "case 5b: happy stub passes with no scenarios" \
	|| report fail "case 5b: happy stub passes with no scenarios" "exit $rc: $out"
run_gate "$r"
[ "$rc" -eq 2 ] && report ok "case 5c: no folder argument is usage exit 2" \
	|| report fail "case 5c: no folder argument is usage exit 2" "exit $rc: $out"

# Case 6: the real #138 reference folder (acceptance demo) passes from the
# repo root with the exact demo command.
case_n=$((case_n + 1))
ref="docs/superpowers/plans/stage1-captures-2026-12-05-issue-138"
if [ -d "$root/$ref" ]; then
	run_gate "$root" "$ref"
	[ "$rc" -eq 0 ] && report ok "case 6: reference artifact passes the gate" \
		|| report fail "case 6: reference artifact passes the gate" "exit $rc: $out"
else
	report fail "case 6: reference artifact passes the gate" "$ref is missing"
fi

echo "cases: $case_n group(s), failures: $fails"
[ "$fails" -eq 0 ] || exit 1
