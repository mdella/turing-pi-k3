# Shared by move-shutdown.sh, power-down.sh, power-on.sh and power-event.sh. Sourced, not run.
IP=([1]=192.168.4.101 [2]=192.168.4.102 [3]=192.168.4.103 [4]=192.168.4.104)
CP=${CP:-$HOME/cluster-move}
ARMED=$CP/armed            # exists from the start of a power-down until the restore has finished; holds STATE and BOOT
ONLINE=$CP/mains-back      # created by "power-event.sh online"
log() { echo "$(date +%H:%M:%S) == $*"; }
bmc() { timeout 25 ssh -i "$HOME/.ssh/bmc_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=8 "${BMC:-root@192.168.1.223}" "$@"; }
# The BMC stores the last on/off command per slot and restores it when mains power returns (bmcd "restoring persisted
# power state"). So "off" also means "stay off after the outage", and "on" means "start by itself again".
slot() { bmc "tpi power $2 -n $1 </dev/null" >/dev/null 2>&1; }
slot_is() { bmc "tpi power status </dev/null" 2>/dev/null | awk -v n="node$1:" '$1==n{print $2}'; }
console() { bmc "tpi uart -n $1 get </dev/null" 2>/dev/null; }   # returns AND empties the buffer
up() { ping -c1 -W1 "${IP[$1]}" >/dev/null 2>&1; }
arm() { mkdir -p "$1" && chmod 700 "$1"; printf 'STATE=%q\nBOOT=%q\n' "$1" "$(cat /proc/sys/kernel/random/boot_id)" > "$ARMED.tmp" && mv "$ARMED.tmp" "$ARMED"; sync; }
