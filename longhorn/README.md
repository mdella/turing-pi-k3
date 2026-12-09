# Longhorn

Replicated block storage for the cluster (3 replicas per volume, NVMe on all 4 nodes). Installed with Helm; the
original install steps are in [the cluster guide](../turing-pi-k3s-guide.md). Longhorn needs the multipathd blacklist
on every node (guide section 3.7).

| Detail | Value |
|---|---|
| Chart | `longhorn/longhorn` **1.11.3** (2026-12-09), values in `values.yaml` |
| Namespace | `longhorn-system` |
| Engine upgrades | manual (`concurrent-automatic-engine-upgrade-per-node-limit` = 0) |
| Backup target | Garage S3 on the NAS, `s3://longhorn-backups@garage/` (since 2026-12-09, see [Backups](#backups)) |

## Backups

Since 2026-12-09, Longhorn backs up selected volumes every night to a Garage S3 bucket on the NAS
(`s3://longhorn-backups@garage/`, `defaultBackupStore` in `values.yaml`). Garage gets its own bucket and key, not
shared with other apps. The owner creates them with a small script that also writes the credential Secret
`longhorn-system/longhorn-backup-s3`. That Secret holds `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and
`AWS_ENDPOINTS`, and it is not stored in this repo. The endpoint is the NAS IP, because the NAS hostname doesn't
resolve on the nodes.

- **Job:** `backup-recurringjob.yaml`, RecurringJob `nas-daily-backup`, 03:30 UTC, keeps 7 backups per volume, 2
  volumes at a time. Backups are incremental after the first one.
- **Volumes:** GitLab data, the Zitadel, Coder and Honcho Postgres volumes, Hermes state, Ghost content and Ghost
  MariaDB. These are crash-consistent block backups: databases come back through their normal crash recovery.
  Apps that have their own dumps (Zitadel, Honcho) keep them.
- **Adding a volume:** label it
  `kubectl -n longhorn-system label volumes.longhorn.io <pvc-…> recurring-job.longhorn.io/nas-daily-backup=enabled`.
  If its PVC has the label `recurring-job.longhorn.io/source: enabled` (the Ghost PVCs do), Longhorn copies job labels
  from the PVC and removes any set on the volume. In that case, label the PVC instead.
- **First run (2026-12-09):** all 7 volumes in about 7 minutes. GitLab was about 22 GB on disk, and the incremental
  run straight after took 49 s.
- **Restore test (2026-12-09):** restored the Coder Postgres backup into a scratch volume with a Longhorn `Volume` that
  has `spec.fromBackup` set to the backup URL (`kubectl -n longhorn-system get backups.longhorn.io <name> -o
  jsonpath='{.status.url}'`). Mounted it through a static PV (`csi.volumeHandle` = volume name) in a throwaway
  `postgres:17` pod. Postgres replayed its WAL, started, and its row counts matched the live database. The scratch
  resources were then deleted.

- **Alerts (2026-12-09):** `LonghornBackupStale`, `LonghornBackupFailed` and `LonghornBackupMetricsMissing` in
  [`../prometheus/alerts/cluster-health-rules.yaml`](../prometheus/alerts/cluster-health-rules.yaml), on the Longhorn
  metrics from [`servicemonitor.yaml`](servicemonitor.yaml). The CronJob alerts there cover `nas-daily-backup` too.
  Alertmanager does not deliver them anywhere yet (see the Prometheus README, Alerting).

To restore a real volume, make a new volume from the backup (Longhorn UI → Backup, or the `Volume` CR above), then
point the workload at it. If the cluster is lost, the backups are still in the bucket. Make a new Garage key for the
bucket, recreate the Secret, set the backup target, and Longhorn lists the backups again.

## Upgrades

Longhorn upgrades one minor version at a time and can't be downgraded.

1. Read the release notes (minimum Kubernetes version, known issues), check every volume is healthy and nothing is
   rebuilding: `kubectl -n longhorn-system get volumes.longhorn.io`.
2. Snapshot the attached volumes (a `Snapshot` CR per volume with `createSnapshot: true` and a common label, so they
   can be deleted together later).
3. Dry-run and diff: `helm upgrade longhorn longhorn/longhorn -n longhorn-system --version <ver> -f longhorn/values.yaml
   --dry-run=server`, compared with `helm get manifest -n longhorn-system longhorn`.
4. Upgrade with `--wait`. The chart runs a pre-upgrade check job; new instance managers start on every node.
5. Engines, one volume at a time: set the volume's `spec.image` to the new `longhorn-engine` image and wait for
   `status.currentImage` to match and the volume to be healthy before the next. Attached volumes upgrade live (about
   7 s each, no pod restart); detached volumes upgrade offline.
6. Delete the old engine images once their ref count is 0 (`kubectl -n longhorn-system get engineimages.longhorn.io`).

After a live engine upgrade the old instance-manager pods keep hosting the engine processes (running the new engine
binary) until each volume is detached and reattached; replicas move to the new instance managers straight away. This is
expected.

### 1.11.1 → 1.11.3 (2026-12-09)

Stability fixes (instance-manager panic during replica rebuild, stuck volume expansion, trim job deadlock, manager
memory); no security advisories. Needs Kubernetes ≥ 1.34 (CSI provisioner v6.3.0). All 25 volumes moved to engine
v1.11.3 and the v1.11.0/v1.11.1 engine images were removed.

1.11 is out of community support (support ends when the next minor's x.y.1 ships; 1.12.1 shipped 2026-08-14). The
next step is 1.12.2 and then 1.13.1, waiting for 1.13.1 because 1.12.2 and 1.13.0 list a known issue where Longhorn's
new default NetworkPolicies can break CSI attach/detach.
