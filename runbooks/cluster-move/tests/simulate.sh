#!/bin/bash
# Runs the power scripts against a simulated board: fake ssh (BMC), ping, kubectl, sudo. Touches nothing real.
{
SRC=$(cd "$(dirname "$0")/.." && pwd); W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; mkdir "$W/bin"; PASS=0; FAIL=0
cat > $W/bin/ssh <<'F'
#!/bin/bash
c="${*: -1}"; [ -e $SIM/bmc-dead ] && exit 255; set -- $c
case "$2 $3" in
"power status") for n in 1 2 3 4; do echo "node$n: $(cat $SIM/slot$n)"; done;;
"power on"|"power off"|"power reset") n=$5; [ $3 = off ] && [ -e $SIM/run$n ] && echo "CUT-WHILE-RUNNING $n" >> $SIM/calls
  echo "$3 $n" >> $SIM/calls; [ $3 = off ] && { echo Off > $SIM/slot$n; rm -f $SIM/run$n; exit; }
  echo On > $SIM/slot$n; k=$(cat $SIM/bad$n 2>/dev/null || echo 0)
  if [ $k -gt 0 ]; then echo $((k-1)) > $SIM/bad$n; echo "end Kernel panic - not syncing" > $SIM/con$n; else touch $SIM/run$n; fi;;
"power event") [ -e $SIM/event.json ] || exit 1; cat $SIM/event.json;;
"true ") ;;
"uart -n") cat $SIM/con$4 2>/dev/null; rm -f $SIM/con$4;; esac
F
cat > $W/bin/ping <<'F'
#!/bin/bash
[ -e $SIM/run${*: -1:1} ] 2>/dev/null; a=${*: -1}; [ -e $SIM/run${a: -1} ]
F
cat > $W/bin/kubectl <<'F'
#!/bin/bash
case "$*" in *"get nodes"*) echo "x SchedulingDisabled";; *"get pod poweroff"*) exit 1;; *bootID*) echo b;;
*"run poweroff-"*) a="$*"; n=${a#*poweroff-}; n=${n:0:1}; echo "os-off $n" >> $SIM/calls; [ -e $SIM/hangs$n ] && exit 0; rm -f $SIM/run$n; echo "reboot: Power down" > $SIM/con$n; [ -e $SIM/mains-returns ] && touch $CP/mains-back;; esac; exit 0
F
cat > $W/bin/sudo <<'F'
#!/bin/bash
case "$*" in *"--no-block k3s") [ -e $SIM/k3s-off ] && echo "k3s start" >> $SIM/calls;; *"stop k3s") touch $SIM/k3s-off; echo "k3s stop" >> $SIM/calls; [ -e $SIM/then-online ] && touch $CP/mains-back; [ -e $SIM/then-low ] && touch $CP/battery-low;;
*pkill*|*killall*) ;; *) echo "node1 $*" >> $SIM/calls;; esac; exit 0
F
printf '#!/bin/bash\nexit 0\n' > $W/bin/pgrep; printf '#!/bin/bash\nexit 0\n' > $W/bin/systemctl; printf '#!/bin/bash\nexit 0\n' > $W/bin/sleep; chmod +x $W/bin/*
export PATH=$W/bin:$PATH T=0 NAS=127.0.0.1/1
setup() { export SIM=$W/$1 CP=$W/$1/cp; mkdir -p $CP; : > $SIM/calls; for n in 1 2 3 4; do echo ${2:-On} > $SIM/slot$n; [ "${2:-On}" = On ] && touch $SIM/run$n; done; echo On > $SIM/slot1; touch $SIM/run1
  D=$SIM/s; mkdir $D; cp $SRC/power-*.sh $SRC/move-shutdown.sh $D/
  printf '#!/bin/bash\necho "prep dumps=${SKIP_DUMPS:-0}" >> $SIM/calls; [ -e $SIM/prep-fails ] && exit 1; echo {} > $STATE/workloads.json\n' > $D/move-prep.sh
  printf '#!/bin/bash\necho "restore need=$NEED" >> $SIM/calls\n' > $D/move-restore.sh; }
armed() { mkdir -p $CP/st; echo {} > $CP/st/workloads.json; printf 'STATE=%s\nBOOT=old\n' $CP/st > $CP/armed; }
is() { local g; g=$(tr '\n' ',' < $SIM/calls); if [ "$g" = "$2" ] && [ "$RC" = "$3" ] && [ "$(ls $CP/armed 2>/dev/null | wc -l)" = "$4" ]; then PASS=$((PASS+1)); echo "ok   $1"; else FAIL=$((FAIL+1)); echo "FAIL $1"; echo "  got  $g rc=$RC marker=$(ls $CP/armed 2>/dev/null | wc -l)"; echo "  want $2 rc=$3 marker=$4"; tail -5 $SIM/out; fi; }
go() { "$@" > $SIM/out 2>&1 < /dev/null; RC=$?; }

DOWN4="os-off 4,os-off 3,off 4,off 3,os-off 2,off 2,"
setup a;                      go $D/power-down.sh --yes;              is "planned shutdown, node1 last" "prep dumps=0,${DOWN4}node1 systemctl poweroff," 0 1
[ "$(cat $SIM/slot[1234] | tr '\n' ' ')" = "On Off Off Off " ] && echo "ok   only slot 1 left on" || { echo "FAIL slots"; FAIL=$((FAIL+1)); }
setup b; touch $SIM/prep-fails; go $D/power-down.sh --yes;            is "prep fails: nothing powered off" "prep dumps=0," 1 1
setup c; touch $SIM/prep-fails; go $D/power-down.sh --yes --minutes 9 --no-hold; is "emergency goes on anyway, no dumps" "prep dumps=1,${DOWN4}node1 systemctl poweroff," 0 1
setup d; touch $SIM/bmc-dead; go $D/power-down.sh --yes;              is "BMC dead: still shuts down" "prep dumps=0,os-off 4,os-off 3,os-off 2,node1 systemctl poweroff," 0 1
setup e; touch $SIM/mains-returns; go $D/power-down.sh --yes;         is "mains back during shutdown: node1 stays, restores" "prep dumps=0,${DOWN4}on 2,on 3,on 4,restore need=4," 0 0
setup f Off; armed;           go $D/power-on.sh;                      is "normal start" "on 2,on 3,on 4,restore need=4," 0 0
setup g Off; armed; echo 1 > $SIM/bad2; go $D/power-on.sh;            is "node2 panics once" "on 2,reset 2,on 3,on 4,restore need=4," 0 0
setup h Off; armed; echo 9 > $SIM/bad3; go $D/power-on.sh;            is "node3 dead: runs on three, marker kept" "on 2,on 3,reset 3,reset 3,on 4,restore need=3," 1 1
setup i Off; armed; echo 9 > $SIM/bad2; echo 9 > $SIM/bad3; go $D/power-on.sh; is "node2 and node3 dead: no restore" "on 2,reset 2,reset 2,on 3,reset 3,reset 3,on 4," 1 1
setup j Off; armed; touch $SIM/bmc-dead; go $D/power-on.sh;           is "BMC dead at start: stops with a message" "" 1 1
setup k;                      go $D/power-on.sh;                      is "no marker: does nothing" "" 0 0
ev() { printf '{"last_power_event":{"event":"ac_failed","seconds_since_power_returned":%s,"nodes_on_before":%s,"nodes_restored":[1],"nodes_waiting":[]}}' "$1" "$2" > $SIM/event.json; }
setup s Off; echo On > $SIM/slot1; touch $SIM/run1; ev 50 "[1,2,3,4]"; UPTIME=40 go $D/power-on.sh; is "power cut, no marker: nodes that were on come back, services untouched" "on 2,on 3,on 4," 0 0
setup t Off; echo On > $SIM/slot1; touch $SIM/run1; ev 50 "[1,2,4]";   UPTIME=40 go $D/power-on.sh; is "power cut: a node that was off before stays off" "on 2,on 4," 0 0
setup u Off; echo On > $SIM/slot1; touch $SIM/run1; ev 90000 "[1,2,3,4]"; UPTIME=40 go $D/power-on.sh; is "node1 alone restarted a day after a power cut: nothing" "" 0 0
setup v Off; echo On > $SIM/slot1; touch $SIM/run1; ev null "[1,2,3,4]"; UPTIME=40 go $D/power-on.sh; is "the board cannot tell how long ago (v2.4): nothing" "" 0 0
setup w Off; echo On > $SIM/slot1; touch $SIM/run1; echo '{"last_power_event":null}' > $SIM/event.json; UPTIME=40 go $D/power-on.sh; is "no power cut recorded: nothing" "" 0 0
setup x Off; echo On > $SIM/slot1; touch $SIM/run1; ev 50 "[1,2,3,4]"; UPTIME=40 go $D/power-on.sh; : > $SIM/calls; UPTIME=4000 go $D/power-on.sh; is "second run in the same boot: nothing" "" 0 0
setup y Off; echo On > $SIM/slot1; touch $SIM/run1; ev 50 "[1,2,3,4]"; echo 9 > $SIM/bad3; UPTIME=40 go $D/power-on.sh; is "power cut, node3 dead: says so, others are up" "on 2,on 3,reset 3,reset 3,on 4," 1 0
setup l; armed; sed -i "s/BOOT=.*/BOOT=$(cat /proc/sys/kernel/random/boot_id)/" $CP/armed; go $D/power-on.sh; is "same boot without --now: does nothing" "" 0 1
setup m; touch $SIM/then-low; go $D/power-event.sh battery 9;         is "UPS notice, 9 min, then battery low" "prep dumps=1,${DOWN4}k3s stop,node1 systemctl poweroff," 0 1
setup o; touch $SIM/hangs3;   go $D/power-down.sh --yes --minutes 20 --no-hold; is "node3 will not stop on battery: slot cut, rest goes on" "prep dumps=0,os-off 4,os-off 3,off 4,CUT-WHILE-RUNNING 3,off 3,os-off 2,off 2,node1 systemctl poweroff," 0 1
setup p; touch $SIM/hangs3;   go $D/power-down.sh --yes;              is "node3 will not stop, planned: stops and says so" "prep dumps=0,os-off 4,os-off 3,off 4," 1 1
setup n; touch $SIM/then-online; go $D/power-event.sh battery 30;     is "UPS notice, 30 min, then mains back: node1 restores" "prep dumps=0,${DOWN4}k3s stop,k3s start,on 2,on 3,on 4,restore need=4," 0 0
setup q;                      go $D/power-event.sh low;               is "battery low without a warning before" "prep dumps=1,${DOWN4}node1 systemctl poweroff," 0 1
setup r; export MAINS_HOST=x1; go $D/power-down.sh --yes --hold;      is "a mains-only device answers: node1 restores" "prep dumps=0,${DOWN4}k3s stop,k3s start,on 2,on 3,on 4,restore need=4," 0 0; unset MAINS_HOST
echo "$PASS passed, $FAIL failed"; [ $FAIL = 0 ]
exit
}
