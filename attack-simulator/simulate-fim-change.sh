#!/usr/bin/env bash
#
# Simulate file integrity changes in the monitored directory.
#
# Wazuh syscheck watches /var/test-fim in real time (see wazuh_manager.conf).
# Creating and modifying files there triggers built-in rules 554 (new file) and
# 550 (modified file), escalated by our custom rules 100010 / 100011.
#
# IMPORTANT: syscheck watches the MANAGER's filesystem, so this script must run
# where /var/test-fim is the manager's directory. In this stack the simulator
# container shares that path with the manager (see docker-compose.yml). To run
# it by hand:  docker compose exec wazuh.manager /attack-simulator/simulate-fim-change.sh
set -euo pipefail

FIM_DIR="${FIM_DIR:-/var/test-fim}"
mkdir -p "$FIM_DIR"

echo "[sim] creating a new file in $FIM_DIR (expect rule 554 / 100011)"
NEWFILE="$FIM_DIR/passwd_shadow_copy_$(date +%s).conf"
cat > "$NEWFILE" <<'EOF'
# simulated sensitive config dropped by an attacker
secret_token=AKIA_SIMULATED_0000
EOF

sleep 2

echo "[sim] modifying an existing monitored file (expect rule 550 / 100010)"
WATCHED="$FIM_DIR/app.conf"
if [ ! -f "$WATCHED" ]; then
    echo "initial=1" > "$WATCHED"
    sleep 2
fi
echo "tampered=$(date +%s)" >> "$WATCHED"

echo "[sim] done. Real-time FIM should alert within a few seconds."
