#!/bin/bash
# Take the whole cluster down for a power outage: services, then node4 + node3, node2, and node1 last. Run on k3-node1.
#   power-down.sh                  asks first; full backups
#   power-down.sh --yes            no question
#   power-down.sh --yes --minutes 9   battery time left; under 12 min = emergency: no database dumps, and a failed
#                                  or slow check does not stop the shutdown
#   --hold / --no-hold             keep node1 on as the monitor, or not. Default: yes with --minutes, no without
# Slots 2-4 are left OFF in the BMC, slot 1 ON: when mains power returns only node1 starts, and power-on.sh (systemd
# unit cluster-power-on) brings the rest back in order.
{
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd); . "$D/power-lib.sh"
YES=0; MIN=999; HOLD=
while [ $# -gt 0 ]; do case $1 in --yes) YES=1;; --minutes) MIN=${2:?}; shift;; --hold) HOLD=1;; --no-hold) HOLD=0;; *) echo "unknown option $1"; exit 2;; esac; shift; done
[[ $MIN =~ ^[0-9]+$ ]] || { echo "--minutes needs a whole number"; exit 2; }
if [ $YES != 1 ]; then read -rp "Shut down all services and power off the whole cluster? Type 'poweroff': " a; [ "$a" = poweroff ] || exit 1; fi
mkdir -p "$CP"; exec 9>"$CP/.lock"; flock -n 9 || { echo "another power-down or power-on is running"; exit 1; }

# A half-finished earlier run keeps its state dir: a new one would record the already stopped workloads as "0 wanted".
if [ -s "$ARMED" ]; then . "$ARMED"; echo "continuing $STATE"; else STATE=$CP/$(date +%Y%m%d-%H%M); fi
arm "$STATE"; export STATE
[ "$MIN" = 999 ] && rm -f "$ONLINE" "$LOW"      # left over from an earlier outage
exec > >(tee -a "$STATE/power-down.log") 2>&1
systemctl is-enabled -q cluster-power-on 2>/dev/null || echo "WARNING: cluster-power-on.service is not enabled; run power-on.sh by hand after the outage"
if [ "$MIN" -lt 12 ]; then
  log "EMERGENCY: $MIN min left, no database dumps"
  # 150 s: scale down + detach took 50 s on 2026-12-30. Whatever is still attached is stopped by the node shutdown.
  FORCE=1 SKIP_DUMPS=1 timeout 150 bash "$D/move-prep.sh" || { log "prep did not finish cleanly, going on"; kubectl cordon k3-node1 k3-node2 k3-node3 k3-node4 >/dev/null 2>&1; }
else
  FORCE=$([ "$MIN" = 999 ] && echo "${FORCE:-0}" || echo 1) bash "$D/move-prep.sh" || { log "prep FAILED. Nothing is powered off. Fix it and re-run, or undo with: power-on.sh --now"; exit 1; }
fi
HARD=$([ "$MIN" = 999 ] && echo 0 || echo 1) HOLD=${HOLD:-$([ "$MIN" = 999 ] && echo 0 || echo 1)} YES=1 bash "$D/move-shutdown.sh"; rc=$?
# 75 = mains power came back before node1 was powered off
[ $rc = 75 ] && { flock -u 9; exec 9>&-; exec bash "$D/power-on.sh" --now; }
exit $rc
}
