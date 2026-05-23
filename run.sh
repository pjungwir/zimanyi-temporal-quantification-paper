#!/usr/bin/env bash
# Test driver for Section 4 of Zimanyi (2006).
# Source .env, set up the schema, run each Case, and print a PASS/FAIL summary.

set -euo pipefail

cd "$(dirname "$0")"

if [[ ! -f .env ]]; then
    echo "ERROR: .env not found. Expected PGPORT/PGHOST/PGDATABASE/PGUSER/PGPASSWORD."
    exit 1
fi
# shellcheck source=/dev/null
source .env
export PGPORT PGHOST PGDATABASE PGUSER PGPASSWORD

PSQL=(psql -v ON_ERROR_STOP=1 --quiet)

echo "=== Setting up schema ==="
"${PSQL[@]}" -f setup.sql >/dev/null
echo "schema ready"
echo

declare -a verdicts=()
for case_file in case1.sql case2.sql case3.sql case4.sql; do
    echo "============================================================"
    out=$("${PSQL[@]}" -f "$case_file")
    # Strip noisy Time: lines that the test files emit.
    echo "$out" | grep -v '^Time:' | sed -E '/^$/N;/^\n$/D'
    verdict_line=$(echo "$out" | grep -E '^\s*(PASS|FAIL) — ' | head -1 | sed 's/^[[:space:]]*//')
    verdicts+=("$(basename "$case_file" .sql): $verdict_line")
    echo
done

echo "============================================================"
echo "Summary:"
for v in "${verdicts[@]}"; do
    echo "  $v"
done

# Non-zero exit if any FAIL.
if printf '%s\n' "${verdicts[@]}" | grep -q '^.*: FAIL'; then
    exit 1
fi
