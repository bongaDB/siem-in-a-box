#!/usr/bin/env bash
#
# Simulate SSH authentication failures (and a brute-force burst).
#
# Writes syslog-formatted sshd "Failed password" lines to the shared log that
# the Wazuh manager tails. These match the built-in sshd decoder -> rule 5710,
# and a burst from one source IP escalates via 5712/5763 -> our custom 100001.
#
# Usage: simulate-failed-logins.sh [count] [src_ip]
set -euo pipefail

LOG="${SIM_LOG:-/var/log/attack-sim/simulated.log}"
COUNT="${1:-10}"
SRC_IP="${2:-203.0.113.66}"      # TEST-NET-3, safe documentation range
HOST="$(hostname)"
USERS=("root" "admin" "test" "oracle" "ubuntu")

mkdir -p "$(dirname "$LOG")"

echo "[sim] writing $COUNT failed SSH logins from $SRC_IP to $LOG"
for i in $(seq 1 "$COUNT"); do
    ts="$(date '+%b %e %H:%M:%S')"
    user="${USERS[$((RANDOM % ${#USERS[@]}))]}"
    port=$(( (RANDOM % 20000) + 40000 ))
    pid=$(( (RANDOM % 90000) + 1000 ))
    echo "${ts} ${HOST} sshd[${pid}]: Failed password for ${user} from ${SRC_IP} port ${port} ssh2" >> "$LOG"
    sleep 0.2
done

echo "[sim] done. Expect Wazuh rule 5710 (per-failure) and 100001 (brute force)."
