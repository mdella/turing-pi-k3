# Prometheus

## Overview

Prometheus is deployed as part of the **kube-prometheus-stack** Helm chart, which bundles
Prometheus, Alertmanager, the Prometheus Operator, kube-state-metrics, and node-exporter
into a single release. The Operator manages Prometheus and Alertmanager configuration
via Kubernetes CRDs (`ServiceMonitor`, `PodMonitor`, `PrometheusRule`, etc.).

## Credentials Setup

`kube-prometheus-stack-values.yaml` contains one `CHANGE_ME` entry:

| Field | Notes |
|---|---|
| `grafana.adminPassword` | Grafana web UI admin password — set before deploying |

Generate a strong password:
```bash
openssl rand -base64 20
```

## Installation

```bash
# Add the Helm repo
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

# Apply CRDs manually first (the chart's CRD upgrade Job fails due to RBAC)
helm pull prometheus-community/kube-prometheus-stack --version 83.6.0 --untar
kubectl apply --server-side -f kube-prometheus-stack/crds/ --force-conflicts

# Create namespace and install
kubectl create namespace monitoring
helm install monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring \
  -f kube-prometheus-stack-values.yaml

# Upgrade (apply CRDs manually first each time)
helm pull prometheus-community/kube-prometheus-stack --version <new-version> --untar
kubectl apply --server-side -f kube-prometheus-stack/crds/ --force-conflicts
helm upgrade monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring \
  -f kube-prometheus-stack-values.yaml
```

### Grafana image only (2026-12-08: 12.4.3 → 12.4.17)

The chart lags Grafana's patch releases, and Grafana publishes its advisories on grafana.com and in the release notes,
not as GitHub advisories. 12.4.4–12.4.17 fix about 40 CVEs (highs include an SSO settings authorization bypass, alerting
contact point credential exposure and folder privilege escalation; one medium is reachable from the login page without
signing in). The image is pinned on the same chart version, so nothing else in the stack changes:

```bash
helm upgrade monitoring prometheus-community/kube-prometheus-stack -n monitoring --version 83.6.0 \
  --reuse-values -f prometheus-lb-values.yaml \
  --set grafana.image.tag=12.4.17 --set grafana.image.sha=<index digest>
```

Dry-run first (`--dry-run=server`, diff against `helm get manifest`): the only changes should be the image and version
labels. Grafana keeps its database in an `emptyDir`, so a restart drops anything made in the UI; dashboards, data sources
and sign-in come from provisioning and Zitadel. Checked after: `/api/health` 12.4.17, sign-in redirect to Zitadel,
32 dashboards, a Prometheus query through Grafana, Alertmanager through Grafana's proxy.

**Gotcha: pinned MetalLB addresses are re-checked on any Service update.** The live release still had
`fd00::210` for Prometheus from before the IPv6 pool moved to `fd00:14::` (2026-11-08); the address was kept only because
it was allocated before the move. The first upgrade changed the Service's version label, MetalLB refused the old address
(`AllocationFailed … not allowed in config`) and Prometheus lost 192.168.4.210 for 11 minutes, while `--wait` timed out.
Always include `-f prometheus-lb-values.yaml` in upgrades.

## Components

| Component | Pod | Purpose |
|---|---|---|
| Prometheus | `prometheus-monitoring-kube-prometheus-prometheus-0` | Metrics collection and storage |
| Alertmanager | `alertmanager-monitoring-kube-prometheus-alertmanager-0` | Alert routing and deduplication |
| Prometheus Operator | `monitoring-kube-prometheus-operator-*` | Manages Prometheus/Alertmanager via CRDs |
| kube-state-metrics | `monitoring-kube-state-metrics-*` | Kubernetes object metrics |
| node-exporter | `monitoring-prometheus-node-exporter-*` (one per node) | Host-level metrics |

## Storage

Prometheus TSDB data is stored on a 20 Gi RWO PVC. Two storage backends have been benchmarked
on this cluster — choose based on your priorities:

### Option A: Longhorn (previous setup)

```yaml
prometheus:
  prometheusSpec:
    storageSpec:
      volumeClaimTemplate:
        spec:
          storageClassName: longhorn
          accessModes: [ReadWriteOnce]
          resources:
            requests:
              storage: 20Gi
```

**Why Longhorn:**
- PVC survives pod rescheduling to any node — Prometheus is not pinned to a specific host
- Replication (configurable, default 2 copies) protects TSDB data against single-node disk failure
- Consistent with other stateful workloads in the cluster

**Why not Longhorn:**
- All I/O crosses the 1 Gb backplane — write throughput capped at ~125 MB/s, compaction reads compete for LAN bandwidth
- WAL segment fsyncs measured at ~128ms (vs <1ms on local NVMe) — causes Prometheus to log slow WAL warnings under high cardinality

---

### Option B: local-path (current — higher performance)

```yaml
prometheus:
  prometheusSpec:
    storageSpec:
      volumeClaimTemplate:
        spec:
          storageClassName: local-path
          accessModes: [ReadWriteOnce]
          resources:
            requests:
              storage: 20Gi
```

**Why local-path:**
- TSDB I/O stays entirely on the local NVMe — no network round-trips for WAL fsyncs or compaction
- Expected 3–5× improvement in WAL fsync latency and compaction throughput (see benchmarks below)
- Lower CPU overhead: no Longhorn replica synchronization on every write

**Why not local-path:**
- PVC is pinned to one node via `nodeAffinity`. If that node is lost, the TSDB data is gone.
- Pod cannot reschedule to a different node unless the PVC is manually migrated
- Prometheus metrics are ephemeral by nature (scraped every 15s) — losing the last 10 days of history is recoverable by waiting, not catastrophic

> **This cluster uses local-path** after the migration documented below: static PV
> `prometheus-tsdb-localpath` (20Gi, `/data/prometheus/tsdb`), pinned to **k3-node4**. For most home lab and
> low-criticality monitoring deployments, the performance gain outweighs the loss of replication.
> For production alerting where historical data must survive node failure, use Longhorn.

---

### Storage Benchmark Results

The benchmark job in `tests/storage-benchmark.yaml` measures the I/O patterns Prometheus actually
uses: WAL fsync writes, compaction sequential reads/writes, and range-query random reads.
See [`tests/README.md`](tests/README.md) for full fio output, phase descriptions, live TSDB
metrics, and instructions for reproducing these results.

**Test environment:** ARM64 Rockchip RK3588 (k3-node4 NVMe), Ubuntu 24.04, fio 3.36.

| Metric | Longhorn | local-path | Improvement |
|---|---|---|---|
| WAL fsync bandwidth | 829 KiB/s | 15.6 MiB/s | **19×** |
| WAL burst write | 162 MiB/s | 359 MiB/s | **2.2×** |
| Compaction read | 110 MiB/s | 1391 MiB/s | **12.6×** |
| Compaction write | 63.6 MiB/s | 1181 MiB/s | **18.6×** |
| Range query reads | 23.8 MiB/s | 196 MiB/s | **8.2×** |
| Mixed r/w (read) | 18.1 MiB/s | 128 MiB/s | **7.1×** |
| Mixed r/w (write) | 7.96 MiB/s | 55.0 MiB/s | **6.9×** |
| fsync micro avg | 66 µs | 17.6 µs | **3.8×** |
| Prometheus WAL fsync/segment | ~128 ms | ~low ms (est.) | **~50–100×** |

---

### Migrating from Longhorn to local-path

```bash
# 1. Scale Prometheus down (prevents split-brain during volume migration)
kubectl scale statefulset -n monitoring \
  prometheus-monitoring-kube-prometheus-prometheus --replicas=0

# 2. Wait for pod to terminate
kubectl wait --for=delete pod/prometheus-monitoring-kube-prometheus-prometheus-0 \
  -n monitoring --timeout=120s

# 3. Delete the existing Longhorn PVC (data will be lost — acceptable for metrics)
kubectl delete pvc -n monitoring \
  prometheus-monitoring-kube-prometheus-prometheus-db-prometheus-monitoring-kube-prometheus-prometheus-0

# 4. Update kube-prometheus-stack-values.yaml: change storageClassName to local-path

# 5. Upgrade the Helm release to apply the new storage class
helm upgrade monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring \
  -f kube-prometheus-stack-values.yaml

# 6. Prometheus will restart and create a fresh local-path PVC — scraping resumes
#    immediately; historical data (pre-migration) is gone
kubectl get pods -n monitoring -w

# 7. Verify the new PVC uses local-path
kubectl get pvc -n monitoring

# 8. After ~5 minutes, capture post-migration TSDB metrics and run the benchmark
#    again to fill in the local-path column in the table above
```

Retention is 10 days (the kube-prometheus-stack chart default). Set `prometheus.prometheusSpec.retention` in values to change it.

## Services

| Service | Type | Address | Port | Purpose |
|---|---|---|---|---|
| `monitoring-kube-prometheus-prometheus` | LoadBalancer | `192.168.4.210` (+ `fd00:14::210`) | 9090 | Prometheus query API (no auth; see [Access](#access)) |
| `monitoring-kube-prometheus-alertmanager` | ClusterIP | — | 9093 | Alertmanager API |
| `monitoring-grafana` | LoadBalancer | `192.168.4.202` | 80 | Grafana UI (dual-stack) |

Prometheus is on the LAN at http://192.168.4.210:9090 (see [Access](#access)). Port-forwarding also works:

```bash
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090
# Then open http://localhost:9090
```

## ServiceMonitors

The stack ships with monitors for all core Kubernetes components. Application-level
ServiceMonitors are defined alongside each application and picked up automatically
because they carry the `release: monitoring` label:

| Application | ServiceMonitor location | Metrics port |
|---|---|---|
| ingress-nginx | `ingress-nginx` namespace | 10254 |
| MariaDB (mysqld_exporter) | `mariadb` namespace | 9104 |
| ProxySQL exporter | `mariadb` namespace | 42004 |
| SeaweedFS (master/filer/volume) | `seaweedfs` namespace | 9327 |
| OpenBao | `openbao` namespace | 8200 (`/v1/sys/metrics`) |
| Longhorn | `longhorn-system` namespace (`longhorn-prometheus`, [`../longhorn/servicemonitor.yaml`](../longhorn/servicemonitor.yaml)) | 9500 |

The Prometheus Operator discovers ServiceMonitors across all namespaces by default
in this configuration — no additional namespace selector changes are needed. A ServiceMonitor without the
`release: monitoring` label is silently ignored: Longhorn's lacked it from install until 2026-12-09, so Longhorn was
never scraped.

## Common Commands

```bash
# Pod status
kubectl get pods -n monitoring

# Prometheus targets (check scrape health)
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090
# open http://localhost:9090/targets

# Check active alerts
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-alertmanager 9093:9093
# open http://localhost:9093

# Reload Prometheus config (usually automatic via Operator)
kubectl rollout restart statefulset/prometheus-monitoring-kube-prometheus-prometheus -n monitoring

# Prometheus storage usage
kubectl exec -n monitoring prometheus-monitoring-kube-prometheus-prometheus-0 -c prometheus -- \
  df -h /prometheus
```

## Access
| UI | Address (cluster LAN) |
|---|---|
| Prometheus | **http://192.168.4.210:9090** (MetalLB, pinned; added 2026-09-27 via [`prometheus-lb-values.yaml`](prometheus-lb-values.yaml)); **no authentication** |
| Grafana | http://192.168.4.202 |
| Alertmanager | ClusterIP only (`kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-alertmanager 9093`) |

Hosts not on the cluster's LAN (e.g. the Mac Studio, which uses another 192.168.4.x network) need an SSH tunnel through
k3-node1, e.g. `ssh -N -L 9090:192.168.4.210:9090 -L 3000:192.168.4.202:80 k3-node1`.

## Alerting

**Live since 2026-12-09:** every `severity=critical` alert goes to a Discord channel, with resolve messages. Everything
else goes to the `"null"` receiver. Before that date no alert was ever delivered: `alerting-values.yaml` had never been
applied. That is how node2 stayed down for four months unnoticed (Ghost, Galera, SeaweedFS S3 and the Ghost DB backups
all broken); `KubeNodeNotReady` and `KubeJobFailed` fired with no one to see them.

| File | What |
|---|---|
| [`alerts/cluster-health-rules.yaml`](alerts/cluster-health-rules.yaml) | `PrometheusRule` (`release: monitoring`). **ClusterNodeDown**: node not Ready for 5m. **BackupLastRunFailed**: latest scheduled run of a `*backup*`/`*snapshot*` CronJob didn't succeed within 2h. **BackupStale**: no success in 26h (suspended CronJobs excluded). Longhorn per-volume checks: **LonghornBackupStale** (a volume that has had a backup has none in 26h), **LonghornBackupFailed** (backup in Error state 15m), **LonghornBackupMetricsMissing** (no Longhorn metrics 2h). OpenClaw: **OpenClawCrashLooping** (3+ restarts in 30m, for 5m), **OpenClawUnavailable** (no available pod for 15m while replicas ≥ 1). All `severity: critical` |
| [`alerts/alertmanager-discord.yaml`](alerts/alertmanager-discord.yaml) | `AlertmanagerConfig`: `severity=critical` → Discord. The webhook URL comes from Secret `monitoring/alertmanager-discord` (key `webhook-url`, created by the owner, never committed) |
| [`alerting-values.yaml`](alerting-values.yaml) | Base Alertmanager config (`"null"` receiver, Watchdog route, inhibit rules); `alertmanagerConfigMatcherStrategy: None`; disables the k3s false positives `KubeControllerManagerDown` / `KubeSchedulerDown` / `KubeProxyDown` |

The Discord receiver is an `AlertmanagerConfig` and not part of `alerting-values.yaml`. The Prometheus Operator in chart
83.6.0 (v0.90.1) checks the config against an Alertmanager schema that lacks Discord `webhook_url_file`, and it refused
the whole config (Helm revision 9; Alertmanager kept running its old config). `alertmanagerConfigMatcherStrategy: None`
stops the operator from limiting that route to `namespace="monitoring"` alerts. The generated route is placed first,
with `continue: true`.

Apply (on top of the deployed release, so its real values such as the Grafana password are kept):
```bash
kubectl apply -f alerts/cluster-health-rules.yaml
# Discord webhook Secret: create it yourself, never commit the URL
read -rsp "Discord webhook URL: " URL; echo
printf '%s' "$URL" | kubectl -n monitoring create secret generic alertmanager-discord --from-file=webhook-url=/dev/stdin; unset URL
helm upgrade monitoring prometheus-community/kube-prometheus-stack --version 83.6.0 -n monitoring \
  --reuse-values -f alerting-values.yaml -f prometheus-lb-values.yaml
# Keep -f prometheus-lb-values.yaml: without it a stale pinned IP can drop Prometheus's LoadBalancer address (2026-12-08).
kubectl apply -f alerts/alertmanager-discord.yaml
```
Check: `kubectl -n monitoring get alertmanager -o jsonpath='{.items[0].status.conditions}'` shows `Reconciled` True.
Inside the Alertmanager pod, `amtool config routes --config.file=/etc/alertmanager/config_out/alertmanager.env.yaml`
lists the `monitoring/discord/discord` route.

Tested 2026-12-09:
- A test alert sent with `amtool alert add … severity=critical` was delivered, and so was its resolve.
- An end-to-end test also worked: a temporary `PrometheusRule` with `expr: vector(1)` fired and resolved through
  Prometheus.
- Across the 4 notifications, `alertmanager_notifications_failed_total{integration="discord"}` stayed at 0.

To send a test alert (from inside the Alertmanager pod; resolve it with the same command plus `--end=<now RFC3339>`):
```bash
amtool --alertmanager.url=http://localhost:9093 alert add DiscordDeliveryTest severity=critical \
  --annotation='summary="test"'
```

## Known Issues / Notes

- **CRD upgrade Job fails** — The chart's built-in CRD upgrade job (`crds.upgradeJob`) fails
  because the Job's ServiceAccount lacks permissions to update CRDs cluster-wide. Workaround:
  set `crds.enabled: false` and apply CRDs manually with `--server-side` before every upgrade.

- **VPA nil pointer** — Setting any `verticalPodAutoscaler.enabled: true` causes a nil pointer
  panic during templating if the VPA CRDs are not installed in the cluster. All three VPA flags
  (`alertmanager`, `prometheus`, `prometheusOperator`) must remain `false` unless you have
  VPA installed.

- **Grafana admin password** — The default `admin` password must be changed before any external
  exposure. See `../grafana/README.md` for Grafana-specific configuration.

## Files

| File | Purpose |
|---|---|
| `kube-prometheus-stack-values.yaml` | Helm values — storage, Grafana service type, VPA flags, CRD handling |
| `tests/storage-benchmark.yaml` | fio benchmark job — run before and after storage migration to compare results |

Grafana dashboard ConfigMaps are stored alongside the application they monitor:

| Dashboard | Location |
|---|---|
| MariaDB + ProxySQL | `../mariadb/grafana-dashboard-mariadb.yaml` |
| SeaweedFS | `../seaweedfs/grafana-dashboard-seaweedfs.yaml` |
| OpenBao | `../openbao/grafana-dashboard-openbao.yaml` |
| ingress-nginx | live only (ConfigMap `grafana-dashboard-ingress-nginx` in `monitoring`), not in repo |
