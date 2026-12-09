# Longhorn

Replicated block storage for the cluster (3 replicas per volume, NVMe on all 4 nodes). Installed with Helm; the
original install steps are in [the cluster guide](../turing-pi-k3s-guide.md). Longhorn needs the multipathd blacklist
on every node (guide section 3.7).

| Detail | Value |
|---|---|
| Chart | `longhorn/longhorn` **1.11.3** (2026-12-09), values in `values.yaml` |
| Namespace | `longhorn-system` |
| Engine upgrades | manual (`concurrent-automatic-engine-upgrade-per-node-limit` = 0) |
| Backup target | none yet: Longhorn volumes have no off-cluster copy |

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
