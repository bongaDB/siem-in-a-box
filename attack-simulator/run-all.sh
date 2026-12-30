#!/usr/bin/env bash
#
# Run every simulation in sequence. This is the simulator container's default
# command; it waits for the manager to be reachable, then fires each scenario.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"

echo "=============================================="
echo " SIEM-in-a-box attack simulator"
echo "=============================================="

# Give the manager a moment to finish starting (compose depends_on + healthcheck
# already gate this, but the manager's analysisd needs a few extra seconds).
sleep "${SIM_START_DELAY:-20}"

echo
echo ">>> [1/3] Failed SSH logins + brute force"
"$HERE/simulate-failed-logins.sh" "${BRUTE_COUNT:-12}" "${BRUTE_SRC:-203.0.113.66}"

echo
echo ">>> [2/3] Suspicious processes"
"$HERE/simulate-suspicious-process.sh"

echo
echo ">>> [3/3] File integrity changes"
"$HERE/simulate-fim-change.sh"

echo
echo "All simulations fired. Open the dashboard (https://localhost) ->"
echo "Threat Hunting / Security events and filter for rule.id:"
echo "  5710, 100001 (brute force), 100010/100011 (FIM), 100020 (suspicious process)"

# Keep the container alive if requested, so you can re-run scenarios via exec.
if [ "${SIM_KEEP_ALIVE:-false}" = "true" ]; then
    echo "[sim] SIM_KEEP_ALIVE=true -> sleeping; re-run scenarios with 'docker compose exec'."
    tail -f /dev/null
fi
