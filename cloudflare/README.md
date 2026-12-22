# Cloudflare Tunnel — geekstyle.net → k3s

The cluster sits behind Starlink CGNAT, so nothing can be port-forwarded in. A **Cloudflare
Tunnel** gets around that: `cloudflared` pods in the cluster dial *out* to Cloudflare and
Cloudflare sends matching public traffic back down those connections.

```
browser ──https──▶ Cloudflare edge (TLS, WAF, Access) ══tunnel══▶ cloudflared pods
                                                                      │ http
                                         ingress-nginx (Host routing) ◀┘  (or a direct origin)
                                                                      │
                                                                  k8s Service
```

| Detail | Value |
|---|---|
| Cloudflare account | the dedicated geekstyle.net account (not the old shared one) |
| Tunnel | `k3s-geekstyle`, **remotely managed** (routing rules live in Cloudflare, not in a local config file) |
| Connector | `cloudflared.yaml` — Deployment, 2 replicas spread across nodes, PDB, pinned image |
| Transport | QUIC (UDP 7844) outbound; falls back to HTTP/2 over 443. No OPNsense changes. |
| Default origin | `http://ingress-nginx-controller.ingress-nginx.svc.cluster.local:80` (Host header preserved) |
| Zone settings | SSL "Full", Always Use HTTPS on, min TLS 1.2 |

## Install

```bash
kubectl create namespace cloudflared
# token: dashboard → Zero Trust → Networks → Tunnels → k3s-geekstyle → install, or
#        API GET /accounts/<acct>/cfd_tunnel/<id>/token
kubectl -n cloudflared create secret generic tunnel-token --from-literal=TUNNEL_TOKEN=<token>
kubectl apply -f cloudflared.yaml
kubectl -n cloudflared logs deploy/cloudflared | grep "Registered tunnel connection"
```

## Publish a hostname (the repeatable pattern)

1. **k8s Ingress** for the host (ingressClass `nginx`, backend = the app's Service). No TLS
   block — TLS terminates at Cloudflare.
2. **Tunnel rule** — add `{hostname, service}` *above* the final `http_status:404` catch-all
   (dashboard: Zero Trust → Networks → Tunnels → k3s-geekstyle → Public hostnames, or API
   `PUT /accounts/<acct>/cfd_tunnel/<id>/configurations` with the full ingress list).
   Normal apps use the ingress-nginx origin above. Exceptions:
   - apps needing end-to-end HTTP/2 / gRPC (Zitadel) → point at their Service directly with
     `originRequest.http2Origin: true`
   - services kept off the LAN ingress (Hermes dashboard) → their Service directly, e.g.
     `http://hermes-dashboard.hermes.svc.cluster.local:9119`
3. **DNS** — proxied CNAME `<host>` → `<tunnel-id>.cfargotunnel.com`.
4. **App config** — the app's public URL becomes `https://<host>`; tell it it's behind a
   TLS-terminating proxy (e.g. GitLab `listen_https=false`).
5. Apps without their own login → put a **Cloudflare Access** application in front.

`originRequest.connectTimeout` etc. take **numbers (seconds)** in the API, not `"30s"`.

## Cloudflare Access

- Team domain `geekstyle-007.cloudflareaccess.com`; login method **Zitadel (geekstyle)** (generic OIDC →
  auth.geekstyle.net, Zitadel app "Cloudflare Access" in project `homelab`).
- Create the Access application **before** publishing DNS for a host that needs it.

## Operations

- Health: `kubectl -n cloudflared get pods`; API `GET /accounts/<acct>/cfd_tunnel/<id>` → `status: healthy`, connection count.
- Upgrade: bump the image tag and digest (keep the old digest in the comment) in `cloudflared.yaml` (keep `--no-autoupdate`), apply; the PDB keeps one connector up.
- 2026-11-26: `2026.9.3` → `2026.11.2`, rolling, no outage (22:17:45–22:18:18 UTC). Picked up Access-related fixes
  (2026.10.0 request paths normalised for Access rules; 2026.11.0 Access no longer bypassed with matrix parameters),
  metrics debug endpoints allowlisted (2026.10.4), and go-jose / OpenTelemetry bumps. Checked after: both pods 4
  QUIC connections each, scm, auth (incl. the h2c login route), blog, coder, Pages 200; hermes, cheshire, luna
  redirect to Access.
- Token rotation: regenerate in the dashboard/API, replace the Secret, `kubectl -n cloudflared rollout restart deploy/cloudflared`.
- Limits (free plan): 100 MB max request body (big git pushes/LFS via LAN/netbird instead).

## Published hostnames

| Host | Origin | Auth |
|---|---|---|
| `scm.geekstyle.net` | ingress-nginx → gitlab | GitLab: "geekstyle (Google)" OIDC via Zitadel (new users blocked until approved), sign-up off, admin 2FA |
| `auth.geekstyle.net` | `^/ui/v2/login` → zitadel-login:3000; rest → zitadel:8080 (h2c) | Zitadel itself |
| `hermes.geekstyle.net` | `http://hermes-dashboard.hermes.svc.cluster.local:9119` (ns hermes; NetworkPolicy: cloudflared only; was node1:9119 until 2026-10-11) | Access (Zitadel, owner) + dashboard OIDC via Zitadel (SSO only) |
| `blog.geekstyle.net` | ingress-nginx → ghost | public; `/ghost` admin behind Access (Zitadel), `/ghost/api/content` bypass |
| `luna.geekstyle.net` | ingress-nginx → luna-webui (Open WebUI → Hermes profile luna) | Access (Zitadel, allowed emails) + Open WebUI SSO (Zitadel project `luna`) |
| `baltar.geekstyle.net` | ingress-nginx → baltar-webui (Open WebUI → Hermes profile baltar) | Access (IdP "Zitadel (baltar)", allowed emails) + Open WebUI SSO (Zitadel project `baltar`) |
| `glitchy.geekstyle.net` | ingress-nginx → glitchy-webui (Open WebUI → Hermes profile glitchy) | Access (IdP "Zitadel (glitchy)", allowed emails) + Open WebUI SSO (Zitadel project `glitchy`) |
| `cheshire.geekstyle.net` | ingress-nginx → cheshire-webui (Open WebUI → Hermes profile cheshire, owner's 1:1 assistant) | Access (Zitadel, owner only) + Open WebUI SSO (Zitadel project `cheshire`) |
| `pages.geekstyle.net` | ingress-nginx → GitLab Pages (namespace in path) | **public**; rate-limited (shared rule with scm: 400 req/10 s per IP, static assets excluded) |
| `paperclip.geekstyle.net` | ingress-nginx → paperclip:3110 | Access (Zitadel, owner) + Paperclip login (sign-up off) |
| `coder.geekstyle.net` | ingress-nginx → coder | no Access; Coder OIDC via Zitadel project `coder` (role grant required), see `../coder/` |

Hermes admin console (`hermes.geekstyle.net`) Access session: **12h** since 2026-10-08 (everyday chat moved to `cheshire`).
