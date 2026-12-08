# cert-manager

| Detail | Value |
|---|---|
| Version | **v1.21.3** (2026-12-08), installed from the upstream static manifest (`cert-manager.yaml`), not Helm |
| Namespace | `cert-manager` (controller, cainjector, webhook; leader election in `kube-system`) |
| ClusterIssuers | `letsencrypt-prod` / `letsencrypt-staging` (HTTP-01 via ingress-nginx), `letsencrypt-dns01` (Cloudflare DNS-01, see `clusterissuer-dns01.yaml`; for LAN/NetBird-only names) |
| Certificates | 7 Let's Encrypt (DNS-01) plus mariadb-operator's own self-signed webhook certificate |

Install: see the [cluster guide](../turing-pi-k3s-guide.md#91-option-a-rancher).

## Upgrades

cert-manager asks for **one minor version at a time** and publishes upgrade notes per minor
(`https://cert-manager.io/docs/releases/upgrading/upgrading-1.X-1.Y`).

```bash
V=v1.X.Y
curl -sfLO https://github.com/cert-manager/cert-manager/releases/download/$V/cert-manager.yaml
kubectl diff -f cert-manager.yaml        # expect images, labels, CRD schema text; nothing local should show
kubectl apply -f cert-manager.yaml
for d in cert-manager cert-manager-cainjector cert-manager-webhook; do kubectl -n cert-manager rollout status deploy/$d; done
```

`kubectl apply` doesn't delete objects a newer manifest drops; check the release notes for removals and delete them by
hand. Right after a restart the controller logs a few `ACME client for issuer not initialised/available`: old Orders
reconcile before the issuers register. Harmless if it stops within seconds.

Check after: `kubectl apply --dry-run=server` of a Certificate (webhook), all Certificates and ClusterIssuers Ready,
`caBundle` present on the cert-manager and mariadb-operator webhook configurations (cainjector), and a real issuance:
a throwaway self-signed Issuer + Certificate, and an early renewal of a DNS-01 certificate (add an `Issuing` condition
to its status, as `cmctl renew` does).

### v1.19.3 → v1.20.5 → v1.21.3 (2026-12-08, security)

v1.19.3 was missing the fix for a high advisory (direct ACME Challenge resources could bypass an Issuer's DNS-01
solver policy and use the ClusterIssuer's DNS credentials; fixed 1.19.6 / 1.20.3), and 1.19 is out of support. 1.21's
breaking changes checked against this setup: the controller's `serviceaccounts/token` Role is gone (no issuer uses
`serviceAccountRef`; the leftover `cert-manager-tokenrequest` Role and RoleBinding were deleted by hand), the
`cert-manager-edit` role no longer creates Challenges/Orders (nothing does), and the metrics port is renamed
`http-metrics` (nothing scrapes it by name). No local changes to the manifest: `kubectl diff` against v1.19.3 was
empty before.

Each step took about 15 s. Checked after: webhook dry run, 8/8 Certificates and 3/3 ClusterIssuers Ready, CA bundles
injected, a self-signed test certificate issued, and `registry-geekstyle-net-tls` renewed a day early through
Let's Encrypt DNS-01 in about 80 s, with ingress-nginx serving the new certificate.
