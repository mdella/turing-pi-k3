#!/bin/bash
# Bring the cluster back after power-down.sh. Started at boot on k3-node1 by cluster-power-on.service; does nothing
# unless power-down.sh left its marker. Safe to re-run.   power-on.sh --now = also in the same boot (undo).
{
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd); . "$D/power-lib.sh"
[ -s "$ARMED" ] || { echo "no power-down recorded, nothing to do"; exit 0; }
exec 9>"$CP/.lock"; flock -n 9 || { echo "another power-down or power-on is running"; exit 1; }
. "$ARMED"
[ "$BOOT" = "$(cat /proc/sys/kernel/random/boot_id)" ] && [ "${1:-}" != --now ] && { echo "node1 has not restarted since the power-down; use --now to undo"; exit 0; }
exec > >(tee -a "$STATE/power-on.log") 2>&1
T=${T:-1}                                    # tests shorten the waits with T=0
nap() { sleep $(( $1 * T )); }
log "restoring from $STATE; settling 60 s in case the power goes again"; [ "${1:-}" = --now ] || nap 60

sudo systemctl start --no-block k3s      # stopped if node1 was the monitor; it waits for node2, so do not wait for it
log "1/4 BMC and NAS"
for i in $(seq 60); do S=$(slot_is 1); [ -n "$S" ] && break; nap 10; done
[ -n "$S" ] || { log "FAILED: no answer from the BMC in 10 min. Switch nodes 2, 3, 4 on in its web page, then run power-on.sh"; exit 1; }
for i in $(seq 60); do timeout 3 bash -c "</dev/tcp/${NAS:-192.168.4.20/3900}" 2>/dev/null && { N=ok; break; }; nap 10; done
[ "${N:-}" = ok ] || log "WARNING: NAS storage does not answer. Going on; GitLab LFS and Longhorn backups will fail until it does"

# A node may hang in early boot (2026-12-30: node2, kernel panic "panic_on_set_domain", fine after one reset).
bring_up() {
  local n=$1 try i c
  up $n && { slot $n on; log "k3-node$n already up"; return 0; }
  for try in 1 2 3; do
    console $n >/dev/null
    if [ "$try" = 1 ] && [ "$(slot_is $n)" != On ]; then slot $n on; else
      # On but silent at the first try: it may just be booting, so wait before resetting it.
      [ "$try" = 1 ] || slot $n reset; fi
    c=
    for i in $(seq 36); do             # 3 min; a normal start answers after 35-40 s
      up $n && { log "k3-node$n is up (try $try)"; return 0; }
      c+=$(console $n | tr -d '\0'); grep -q 'end Kernel panic' <<<"$c" && { log "k3-node$n: kernel panic at boot"; break; }
      nap 5
    done
    printf '%s' "$c" | tail -c 20000 > "$STATE/console-node$n-try$try.txt"
    log "k3-node$n did not start (try $try of 3)"
  done
  return 1
}
OK=1; BAD=
log "2/4 node2, then node3 (two of nodes 1-3 are needed for the Kubernetes API), then node4"
for n in 2 3 4; do
  if bring_up $n; then OK=$((OK+1)); else BAD+=" k3-node$n"; fi
done
[ "$OK" -ge 3 ] || { log "FAILED: only $OK nodes up, not starting services. Down:$BAD. Fix, then run power-on.sh again"; exit 1; }
[ -z "$BAD" ] || log "WARNING: going on without$BAD"

log "3/4 services"
if [ -s "$STATE/workloads.json" ]; then
  export STATE; NEED=$OK bash "$D/move-restore.sh" || { log "FAILED: move-restore.sh; see above, then run power-on.sh again"; exit 1; }
else
  echo "    services were never stopped, only uncordoning"; kubectl uncordon k3-node1 k3-node2 k3-node3 k3-node4
fi

log "4/4 slots back to normal (start by themselves when power returns)"
for n in 1 2 3 4; do echo "    node$n: $(slot_is $n)"; done
[ -z "$BAD" ] || { log "PARTLY DONE: still down:$BAD. Run power-on.sh again once fixed"; exit 1; }
mv "$ARMED" "$STATE/armed.done"; rm -f "$ONLINE" "$LOW"; log "cluster is back"
exit 0
}
