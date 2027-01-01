# Cluster power-down / power-up

For a power outage or any planned full stop. Run on **k3-node1**.

| Command | Use |
|---|---|
| `power-down.sh` | Everything in one go: backups, services, nodes 4+3, node 2, node 1. Asks first (`--yes` skips). `--minutes N` = battery time left; under 12 it skips the database dumps and goes on after a failed check. |
| `power-on.sh` | Runs by itself when node1 starts (`cluster-power-on.service`). If `power-down.sh` left `~/cluster-move/armed`: starts node2, node3, node4 through the BMC, then `move-restore.sh`. Without the marker: see "A power cut nobody announced". `--now` undoes a power-down that stopped halfway. |
| `power-event.sh battery N` / `online` / `low` | For a UPS notice. `battery` waits 2 min for the mains to return (less if under 14 min are left), then runs `power-down.sh`. `low` switches node1 off too. |
| `tests/simulate.sh` | Tests all of the above against a fake BMC and cluster, in about 30 s. Run it after every change. |

**How the slots behave.** The BMC has no power-on policy per node. It stores the last on/off command for each slot and
restores that when mains power returns (`cold boot: restoring persisted power state` in its log). So the scripts switch
slots 2-4 off once their OS has stopped, and always leave slot 1 on. `tpi power on` during the restore makes a slot
start by itself again.

**A power cut nobody announced** (since 2027-01-01). Without a UPS notice nothing runs `power-down.sh`, so there is no
marker. `power-on.sh` then asks the BMC (`tpi power event --json`, needs the BMC firmware with the power-restore work):
did the whole board get its power back shortly before node1 started (at most 10 minutes, `CUT_WINDOW`)? If yes, it
switches on the nodes that were on before the cut, node2 first, and leaves the services to Kubernetes, because nothing
stopped them. A node that was switched off on purpose stays off. If node1 alone restarted, or the BMC is older, or the
board can't tell how long it has had power (v2.4), it does nothing. This is what lets the BMC keep nodes 2-4 off after
a power cut (policy `always-off`) with node1 `always-on`: node1 decides. The catch: if node1 doesn't start, or can't
reach the BMC within two minutes, nodes 2-4 stay off until someone switches them on.

**node1 as the monitor.** With `--minutes` (so after a UPS notice) or `--hold`, node1 stays on after nodes 2-4 are off,
with Kubernetes stopped and its disks quiet. When the mains has been back for a minute it restores the cluster. On
`power-event.sh low` it switches itself off; if the battery ends first, it restores at its next start. Until the UPS can
send notices, `MAINS_HOST=<address>` does the same job: any device with an address that is *not* on the UPS. When it
answers ping again, the mains is back.

**What the scripts guard against** (all seen on 2026-12-30/31, except the last two):
- A power-off pod that never ran, and ran at the next start instead. The pod now checks the node's boot ID.
- A kernel panic at cold start (`panic_on_set_domain set`, node2). Up to two resets; the console is kept in the state dir.
- All slots stored as off, so nothing started when power returned. Slot 1 is checked before node1 stops.
- Nodes listed as Ready from before the outage. The restore wants a heartbeat under 60 s old.
- One node that stays down: services start on three nodes, and the marker stays for another run.
- Mains power back while shutting down: node1 stays on and restores.

**Known gaps**
- Without the monitor, or after `low`: if the mains returns before the battery is empty, the BMC never loses power, so
  nothing starts node1. Reset slot 1 in the BMC web
  page; the rest follows. The fix is a UPS that cuts its output after the shutdown (NUT `killpower`).
- Nothing calls `power-event.sh` yet: the UPS has to report to the NAS first. The network gear needs to be on the UPS.
- The NAS is not shut down by these scripts. It has to go after the cluster and come back before it.
- The whole chain has only run in the simulation. Do one planned run before trusting it.

**Install** (node1 only):
```bash
sudo install -m 644 cluster-power-on.service /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable cluster-power-on
```

**Measured, 2026-12-30:** 8 min in all with the nodes one by one. Prep 2 min 38 s (dumps and backup jobs 1:43,
Longhorn detach 0:42), then about 1 min 45 s per node. With node4 and node3 together: about 6-7 min; without dumps 4-5.
Restore 2026-12-31: node2 answered 39 s after its reset, node3 35 s; all services were ready 8 min after node2 started.

---

# The single steps

Written for the move to a new UPS (planned 2026-10-12, moved to the afternoon of 2026-10-13 PDT) and the Arista switch, which removes the wireless eero hop between the
Turing Pi and OPNsense. Reusable for any planned full outage. Run everything on **k3-node1**.

| Step | Script | Time | What it does |
|---|---|---|---|
| 1 | `move-prep.sh` | ~25–40 min | Checks: nodes Ready, Longhorn healthy, Galera size 3, Hermes delivery ledger has no undelivered messages (otherwise aborts; `FORCE=1` skips). Then the backups listed below, suspends all CronJobs, scales every non-operator Deployment/StatefulSet with a Longhorn PVC to 0 (20 workloads when checked on 2026-10-12), waits until **all Longhorn volumes are detached**, and cordons all nodes. |
| 2 | `move-shutdown.sh` | ~10 min | Asks you to type `poweroff`, then powers off node4 + node3 together, then node2 (one-shot privileged pod per node), waits for each to stop and switches its slot off. Powers off node1 last, which ends any Claude session running there. |
| — | (physical) | | Unplug, move, plug into the Arista/UPS. **BMC firmware upgrade goes here**, see below. |
| 3 | `move-restore.sh` | ~45–60 min | Waits for 4 Ready nodes; pings OPNsense and node2 (wired should be <1 ms, the wireless hop was 5–6 ms); uncordons; waits for longhorn-manager and the Galera operator's recovery; scales StatefulSets back up, then Deployments (GitLab gets 25 min); resumes the CronJobs; smoke checks. |

State lives in `~/cluster-move/<date>/` on node1 (mode 700, **not in git**): `workloads.json`, `cronjobs.txt`, and
the backups.

**Backups taken by `move-prep.sh`:**
- etcd snapshot `pre-move-*`, copied into the state dir
- Galera `mariadb-dump --all-databases`
- Ghost MariaDB dump
- on-demand runs of the honcho, zitadel and ghost backup CronJobs

**Smoke checks run by `move-restore.sh`:**
- Longhorn volumes healthy
- no stuck pods
- OpenBao unsealed
- scm, blog, auth and luna URLs answer
- Hermes uses the base venv (the `installs/` trap)
- Luna and Cheshire reply through their bridges

**Not touched:**
- Galera (operator-managed, local-path): it stops with the nodes and the mariadb-operator's Galera recovery
  bootstraps from the most advanced node at start.
- local-path workloads: OpenBao, Prometheus, Paperclip, Uptime Kuma, Hombre.
- Host services (netbird, Ziti routers, Docker) stop and start with the OS.

**Manual after restore:**
- Send Mickey a Signal message.
- Run `netbird status` on a node.
- The NetBird discovery log continues by itself (`kube-system/nb-discovery`).

## BMC firmware upgrade

Do it **after the move with all four node slots powered off**, before step 3:
- A BMC upgrade reboots the BMC, and the BMC owns slot power, so nothing should be running when it does.
- It doesn't need the cluster. Firmware source and versions: `bmc/README.md`.

Steps:
1. Back up the BMC settings.
2. Upgrade from the BMC web UI (Upgrade Firmware → file → verify → reboot).
3. Check that the BMC is back at `192.168.1.223` and the node **USB mode is not "Flash"**. Flash mode leaves a node
   stuck in maskrom; see the node2 rebuild notes.
4. Power on slot 1 from the BMC. `power-on.sh` starts the others and restores.

If the upgrade fails, the v2 firmware falls back to the previous image, so the nodes can still be powered on.

## First real run (2026-10-30 to 2026-11-01)

`move-restore.sh` took 14 minutes (08:20-08:34Z) with no manual steps: 4 nodes uncordoned, Galera at 3 members, all
workloads and 8 CronJobs back, 20 Longhorn volumes attached and healthy, OpenBao unsealed.

What the smoke checks reported, and why:
- `502 scm.geekstyle.net`: GitLab was Ready seconds earlier and the route hadn't settled; 200 within a minute.
- `hermes venv WRONG`: false alarm, fixed. PID 1 in that pod is `/pause` (shared process namespace) and unreadable, so
  the check now looks for the `hermes_cli` process.
- `OAuth access token has been revoked` from Luna and Cheshire: real, unrelated to the move. Run
  `hermes/k8s/reauth-anthropic.sh` from an interactive SSH session on node1.

`move-shutdown.sh` leaves its `poweroff-N` pods behind in `kube-system`; `move-restore.sh` deletes them.
