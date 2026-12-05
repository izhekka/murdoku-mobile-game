#!/bin/sh
# stage1_gate.sh <folder> [scenario ...] — hard gate for stage-1 visual
# evidence (issue #140). Exits 0 only if <folder> exists, is gitignored,
# holds >=1 sheet-*.png plus >=1 non-sheet PNG (overall, and per scenario
# declared on the command line — case-sensitive filename substring), and
# contains no empty files. The stage-1 executor runs it BEFORE writing its
# report; the orchestrator re-runs it before surfacing a stage-1 stop.
# stdlib + git only.
set -u

if [ "$#" -lt 1 ]; then
	echo "usage: stage1_gate.sh <folder> [scenario ...]" >&2
	exit 2
fi

dir=$1
shift
[ -d "$dir" ] || { echo "FAIL: folder missing: $dir"; exit 1; }
abs=$(cd "$dir" && pwd) || { echo "FAIL: cannot resolve: $dir"; exit 1; }

if ! git -C "$abs" check-ignore -q -- "$abs"; then
	echo "FAIL: not gitignored: $abs"; exit 1
fi

sheets=$(find "$abs" -type f -name 'sheet-*.png' | wc -l | tr -d ' ')
if [ "$sheets" -lt 1 ]; then
	echo "FAIL: no sheet-*.png in $abs"; exit 1
fi

caps=$(find "$abs" -type f -name '*.png' ! -name 'sheet-*' | wc -l | tr -d ' ')
if [ "$caps" -lt 1 ]; then
	echo "FAIL: no non-sheet PNG in $abs"; exit 1
fi

for s in "$@"; do
	if [ -z "$(find "$abs" -type f -name "*$s*.png" ! -name 'sheet-*' -print -quit)" ]; then
		echo "FAIL: scenario '$s' has no non-sheet PNG"; exit 1
	fi
done

empty=$(find "$abs" -type f -size 0 -print -quit)
if [ -n "$empty" ]; then
	echo "FAIL: empty file: $empty"; exit 1
fi

echo "PASS: $abs ($sheets sheet(s), $caps capture(s), no empty files)"
exit 0
