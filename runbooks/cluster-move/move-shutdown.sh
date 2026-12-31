#!/bin/bash
# Clean full-cluster power-down, step 2 of 3 (run on k3-node1 AFTER move-prep.sh). Powers off node4 and node3
# together, then node2 (via a one-shot privileged pod pinned to each node — nodeName bypasses the cordon), waits for each
# to stop answering ping, then powers off node1 itself. etcd keeps quorum until node2 goes; after that the API is gone,
# which is why node1 is last and nothing after that point uses kubectl.
# Slots 2-4 are then off in the BMC and stay off when power returns; node1 starts first and runs power-on.sh.
set -uo pipefail
# 2026-10-30: node3 took over 3 min to stop answering ping after systemctl poweroff (NotReady after ~1 min), so the
# wait is 6 min, and a re-run skips nodes that are already down.
. "$(cd "$(dirname "$0")" && pwd)/power-lib.sh"
[ -n "${DRY:-}" ] || [ -s "$ARMED" ] || arm "${STATE:-$CP/$(date +%Y%m%d)}"     # so node1 restores by itself at its next start
kubectl get nodes --no-headers | grep -q "SchedulingDisabled" || { echo "nodes not cordoned — run move-prep.sh first"; exit 1; }
# YES=1 skips the question (power outage, unattended run).
if [ "${YES:-0}" != 1 ]; then read -rp "Power off the whole cluster now? Type 'poweroff': " a; [ "$a" = poweroff ] || exit 1; fi

# The pod only acts on the boot it was made for. 2026-12-30: a pod created while node3 was already going down never
# ran, stayed bound to the node, and powered node3 off again 2.5 min after the mains came back. The boot ID stops that
# (a time limit would not: the node clocks are wrong for the first seconds after a cold start).
off() {
  local n=$1 boot
  echo "$(date +%H:%M:%S) == powering off k3-node$n"
  if ! ping -c2 -W1 ${IP[$n]} >/dev/null 2>&1; then echo "   k3-node$n already down"; return; fi
  if kubectl -n kube-system get pod poweroff-$n >/dev/null 2>&1; then
    echo "   poweroff-$n exists, k3-node$n was already told; only waiting (delete the pod to send it again)"; return; fi
  console $n >/dev/null          # empty the buffer, so a "Power down" seen later is from this shutdown
  boot=$(kubectl get node k3-node$n -o jsonpath='{.status.nodeInfo.bootID}'); [ -n "$boot" ] || { echo "   no boot ID for k3-node$n"; exit 1; }
  kubectl -n kube-system run poweroff-$n --restart=Never --image=alpine:3.20 ${DRY:+--dry-run=server -o yaml} --overrides='{"spec":{"nodeName":"k3-node'$n'","hostPID":true,"tolerations":[{"operator":"Exists"}],"containers":[{"name":"p","image":"alpine:3.20","securityContext":{"privileged":true},"command":["nsenter","-t","1","-m","-u","-n","-i","-p","--","sh","-c","[ $(cat /proc/sys/kernel/random/boot_id) = '$boot' ] || exit 0; sleep 2; systemctl poweroff"]}]}}' > "${DRY:-/dev/null}" || { echo "   could not create poweroff-$n"; exit 1; }
}
gone() {
  local n=$1
  # On battery (HARD=1) a node that will not stop within 4 min is cut, so that the others still stop cleanly.
  local t0=$SECONDS max=360; [ "${HARD:-0}" = 1 ] && max=240
  for i in $(seq $((max/2))); do [ $((SECONDS-t0)) -ge $max ] && break; ping -c1 -W1 ${IP[$n]} >/dev/null 2>&1 || break; sleep 2; done
  ping -c1 -W1 ${IP[$n]} >/dev/null 2>&1 && {
    [ "${HARD:-0}" = 1 ] && { echo "$(date +%H:%M:%S)    WARNING: k3-node$n did not stop in 4 min, cutting its power"; slot $n off; return; }
    echo "   k3-node$n still answers after 6 min — check it (BMC console), then re-run"; exit 1; }
  echo "$(date +%H:%M:%S)    k3-node$n is down"
  # Cut the slot only once the kernel reports it has stopped (the network goes first, the disks after it).
  local c= ; for i in $(seq 12); do c+=$(console $n | tr -d '\0'); grep -q 'reboot: Power down' <<<"$c" && break; sleep 5; done
  slot $n off; [ "$(slot_is $n)" = Off ] && echo "   slot $n off, and stays off when power returns" || echo "   WARNING: slot $n not switched off (BMC?); it will start together with node1"
}
# node4 (worker) and node3 go together: etcd keeps quorum on node1 + node2. About 1 min 45 s per node (2026-12-30).
off 4; off 3
[ -n "${DRY:-}" ] && exit 0      # DRY=<file>: only validate the pods against the API server
gone 4; gone 3; off 2; gone 2
[ "$(slot_is 1)" = On ] || slot 1 on   # node1 has to start by itself
if [ "${HOLD:-0}" = 1 ]; then hold && exit 75; fi
[ -e "$ONLINE" ] && { echo "$(date +%H:%M:%S) == mains power is back: node1 stays on"; exit 75; }
echo "$(date +%H:%M:%S) == powering off k3-node1 (this session ends here)"
sync; sudo systemctl poweroff
