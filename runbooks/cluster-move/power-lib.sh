# Shared by move-shutdown.sh, power-down.sh, power-on.sh and power-event.sh. Sourced, not run.
IP=([1]=192.168.4.101 [2]=192.168.4.102 [3]=192.168.4.103 [4]=192.168.4.104)
CP=${CP:-$HOME/cluster-move}
ARMED=$CP/armed            # exists from the start of a power-down until the restore has finished; holds STATE and BOOT
ONLINE=$CP/mains-back      # created by "power-event.sh online"
LOW=$CP/battery-low        # created by "power-event.sh low"
log() { echo "$(date +%H:%M:%S) == $*"; }
bmc() { timeout 25 ssh -i "$HOME/.ssh/bmc_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=8 "${BMC:-root@192.168.1.223}" "$@"; }
# The BMC stores the last on/off command per slot and restores it when mains power returns (bmcd "restoring persisted
# power state"). So "off" also means "stay off after the outage", and "on" means "start by itself again".
slot() { bmc "tpi power $2 -n $1 </dev/null" >/dev/null 2>&1; }
slot_is() { bmc "tpi power status </dev/null" 2>/dev/null | awk -v n="node$1:" '$1==n{print toupper(substr($2,1,1)) tolower(substr($2,2))}'; }   # tpi 3.7 prints "On" but "off"
console() { bmc "tpi uart -n $1 get </dev/null" 2>/dev/null; }   # returns AND empties the buffer
up() { ping -c1 -W1 "${IP[$1]}" >/dev/null 2>&1; }
# node1 stays on as the monitor: Kubernetes stopped and disks quiet, so that even a sudden end of the battery is harmless.
# Returns 0 when the mains is back for a minute, 1 when the battery is nearly empty.
# MAINS_HOST (optional): a device that is NOT on the UPS; when it answers ping, the mains is back. Works without a UPS notice.
hold() {
  local ok=0 s
  log "node1 stays on as the monitor; stopping Kubernetes on it"
  sudo systemctl stop k3s
  for s in $(pgrep -f containerd-shim-runc-v2); do sudo pkill -TERM -P "$s"; done; sleep 30   # let databases close first
  sudo /usr/local/bin/k3s-killall.sh >/dev/null 2>&1; sync
  log "waiting for the mains (power-event.sh online${MAINS_HOST:+, or $MAINS_HOST answering}) or a low battery (power-event.sh low)"
  while :; do
    [ -e "$LOW" ] && [ ! -e "$ONLINE" ] && { log "battery is low"; return 1; }
    if [ -e "$ONLINE" ] || { [ -n "${MAINS_HOST:-}" ] && ping -c1 -W1 "$MAINS_HOST" >/dev/null 2>&1; }; then ok=$((ok+1)); else ok=0; fi
    [ $ok -ge 12 ] && { log "the mains has been back for a minute"; return 0; }
    sleep 5
  done
}
arm() { mkdir -p "$1" && chmod 700 "$1"; printf 'STATE=%q\nBOOT=%q\n' "$1" "$(cat /proc/sys/kernel/random/boot_id)" > "$ARMED.tmp" && mv "$ARMED.tmp" "$ARMED"; sync; }
