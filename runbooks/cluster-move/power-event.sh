#!/bin/bash
# Entry point for a UPS notice (NUT upssched on node1, or by hand).
#   power-event.sh battery MINUTES   mains lost, MINUTES of battery left
#   power-event.sh online            mains back
#   power-event.sh low               battery nearly empty: node1 stops being the monitor and goes off
# On battery it waits up to GRACE seconds (default 120) for the mains to return, but never beyond the point where fewer
# than 12 minutes would be left, then runs power-down.sh.
{
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd); . "$D/power-lib.sh"; mkdir -p "$CP"
case ${1:-} in
online) touch "$ONLINE"; log "mains power is back";;
battery)
  M=${2:?minutes left}; [[ $M =~ ^[0-9]+$ ]] || { echo "minutes must be a whole number"; exit 2; }
  rm -f "$ONLINE" "$LOW"
  exec 8>"$CP/.event"; flock -n 8 || { echo "already handling an outage"; exit 0; }
  W=$(( (M-12)*60 )); [ $W -gt "${GRACE:-120}" ] && W=${GRACE:-120}; [ $W -lt 0 ] && W=0
  log "on battery, $M min left; shutting down in $W s unless the mains returns"
  for ((s=0; s<W; s+=2)); do [ -e "$ONLINE" ] && { log "mains is back, nothing to do"; exit 0; }; sleep 2; done
  exec "${DOWN:-$D/power-down.sh}" --yes --minutes $(( M - W/60 ));;
low) touch "$LOW"; log "battery is low"
  [ -e "$ARMED" ] || exec "${DOWN:-$D/power-down.sh}" --yes --minutes 5 --no-hold;;
*) echo "usage: power-event.sh battery MINUTES | online | low"; exit 2;;
esac
exit 0
}
