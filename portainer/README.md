# Portainer CE — cluster management UI (192.168.4.200)

| Detail | Value |
|---|---|
| Chart | `portainer/portainer` 245.4.1, image pinned to Portainer CE **2.45.4** (LTS) in `values.yaml` |
| Namespace | `portainer` |
| Access | LoadBalancer 192.168.4.200 and fd00:14::201 (ULA): `https://…:9443` (self-signed), `http://…:9000`; 8000 = Edge agent tunnel. No ingress, not published through Cloudflare |
| Data | PVC `portainer` (Longhorn 10 Gi), BoltDB `portainer.db` |
| Rights | ServiceAccount `portainer-sa-clusteradmin` bound to `cluster-admin`: whoever is admin in Portainer is cluster admin |

Install and the admin password reset are in the [cluster guide](../turing-pi-k3s-guide.md#92-option-b-portainer).

## Upgrades

```bash
kubectl apply -f - <<'SNAP'   # Longhorn snapshot of the data volume first
apiVersion: longhorn.io/v1beta2
kind: Snapshot
metadata: {name: portainer-pre-X-Y-Z, namespace: longhorn-system}
spec: {volume: <pvc volume name>, createSnapshot: true}
SNAP
helm upgrade portainer portainer/portainer -n portainer --version <chart> -f portainer/values.yaml --wait
```

Use `-f values.yaml`, **not `--reuse-values`**: with `--reuse-values` Helm keeps the old chart's computed image tag, and
the April 2026 upgrade to chart 239.1.0 kept running 2.33.7 that way. Portainer migrates its database on start and
has no downgrade path; rollback is the Longhorn snapshot plus the old image. Charts are numbered after the app
(245.4.x = 2.45.4). Two LTS lines run side by side (2.39.x, 2.45.x); check which one fixes the open advisories.

### 2.33.7 → 2.45.4 (2026-12-08, security)

2.33.7 was on a finished LTS line with advisories fixed in 2.33.8, 2.39.x and 2.45.x, among them high ones for
Kubernetes authorization continuing after a failed token check, Docker plugin endpoints (host RCE) and stack takeover.
2.45.4 fixes all published advisories; 2.39.9 leaves some open. Breaking change on the way (2.41): new CSRF
protection, where trusted origins must be full URLs. Not relevant here (no reverse proxy, no trusted origins set).

Snapshot `portainer-pre-2-45-4` first. The upgrade took about 35 s; the log shows the database migrated
2.33.7 → 2.45.4 (2.40.0, 2.43.0, 2.44.0, 2.45.0 steps) without errors. The new chart also moves the probes to HTTP
:9000 and adds a startup probe. Checked after: `/api/system/status` reports 2.45.4, the UI answers on IPv4 and IPv6,
API calls without a token get 401, the admin account still exists. A sign-in was left to the owner.
