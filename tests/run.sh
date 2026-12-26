#!/bin/sh
# Runs the tests side by side, six at a time.
cd "$(dirname "$0")" || exit 1
for f in test_*.py; do
    grep -oE '^class \w+|def test_\w+' "$f" | awk -v m="${f%.py}" '/^class/{c=$2} /^def/{print m "." c "." $2}'
done |
    xargs -P 6 -I{} sh -c 'o=$(python3 -m unittest {} 2>&1) && echo "ok    {}" || { echo "FAIL  {}"; echo "$o" | cut -c1-300 | tail -25; exit 1; }'
