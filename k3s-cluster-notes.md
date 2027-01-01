# k3s Cluster Notes
_Last updated: 2026-11-01_

## Cluster Overview
- **4 nodes**: k3-node1/2/3 (control-plane+etcd, 192.168.4.101-103), k3-node4 (worker, 192.168.4.104)
- **OS**: Ubuntu 24.04 LTS on ARM (Rockchip) — node1/node3 24.04.4, node2/node4 24.04.5
- **k3s version**: v1.37.2+k3s1, etcd v3.7.1-k3s3, containerd 2.3.7-k3s1 (patch upgrade 2026-11-20, see below; 1.37.1 on 2026-10-07; before that 2026-09-26 via system-upgrade Plans: 1.35.3 → 1.36.4 → 1.37.0, one minor at a time). Both Plans now pin `v1.37.2+k3s1`. k9s v0.51.0 in `/usr/local/bin` on all nodes.
- **containerd**: 2.3.4-k3s1 (runc 1.4.2)
- **VIP**: 192.168.4.100 (kube-vip)
- **Network**: VLAN 14 on the Netgear GS110EMX core switch (since 2026-11-14; was geekstyle-sw1) (IPv4) with IPv6 from OPNsense and a delegated /64 per node; see `network/README.md`

## Installed Stack
| Component | Namespace | IP / Access |
|---|---|---|
| cert-manager | cert-manager | — |
| ingress-nginx | ingress-nginx | 192.168.4.201 |
| MetalLB v0.15.3 | metallb-system | Pool: 192.168.4.200–220 |
| Longhorn | longhorn-system | — |
| Prometheus + Grafana | monitoring | 192.168.4.202 |
| OpenBao (Vault fork) | openbao | — |
| Portainer | portainer | 192.168.4.200 |
| Ghost blog | ghost | 192.168.4.204 (LAN); public https://blog.geekstyle.net via tunnel |
| openclaw agents gateway | openclaw | 192.168.4.203 |
| AI Services (Ollama/RKLLaMA NPU/LiteLLM/LibreTranslate/Open WebUI) | ai-services | via ingress (ai/chat/translate.geekstyle.net) |
| Honcho agent memory (v3.7.0) + Hombre UI | honcho | API netbird `:8800` / LAN `:30800` (JWT); UI netbird `:8801` / LAN `:30801` (login) |
| MariaDB Galera (mariadb-operator) + ProxySQL | mariadb | ProxySQL 192.168.4.207:3306 |
| SeaweedFS (S3) | seaweedfs | 192.168.4.208:8333; https://s3.geekstyle.net (LAN/netbird) |
| Uptime Kuma | uptime-kuma | https://uptime.geekstyle.net (ingress, LAN/netbird only) |
| GitLab CE + runner + Pages + registry | gitlab | https://scm.geekstyle.net, https://pages.geekstyle.net; registry.geekstyle.net (LAN/netbird) |
| Cloudflare Tunnel `k3s-geekstyle` | cloudflared | — |
| Zitadel IdP | zitadel | https://auth.geekstyle.net |
| External Secrets Operator 2.11.0 | external-secrets | — |
| Hermes Agent (Mickey/Cheshire/Luna gateway, signal-cli, sandboxes, render) | hermes | ClusterIP; dashboard https://hermes.geekstyle.net |
| Luna (Open WebUI → Hermes) | luna | https://luna.geekstyle.net |
| Baltar (Open WebUI → Hermes, 2026-12-04) | baltar | https://baltar.geekstyle.net |
| Glitchy (Open WebUI → Hermes, 2026-12-22) | glitchy | https://glitchy.geekstyle.net |
| Cheshire (Open WebUI → Hermes) | cheshire | https://cheshire.geekstyle.net |
| Coder | coder | https://coder.geekstyle.net |
| Paperclip | paperclip | https://paperclip.geekstyle.net |
| Ziti echo demo | demo | 192.168.4.206 |
| Jellyfin (scaled to 0) | jellyfin | — |
| system-upgrade-controller v0.19.0 | system-upgrade | — |

## IP Allocations (MetalLB)
| IP | Service |
|---|---|
| 192.168.4.200 | Portainer |
| 192.168.4.201 | ingress-nginx |
| 192.168.4.202 | Grafana |
| 192.168.4.203 | openclaw |
| 192.168.4.204 | Ghost (LAN; public via tunnel) |
| 192.168.4.205 | `default/django-svc` — orphan (no pods/endpoints since 2026-04), candidate for cleanup |
| 192.168.4.206 | `demo/echo-server` (Ziti echo demo) |
| 192.168.4.207 | ProxySQL external |
| 192.168.4.208 | SeaweedFS S3 |
| 192.168.4.209 | free (Uptime Kuma moved behind the ingress 2026-11-02) |
| 192.168.4.210 | Prometheus :9090 (no auth) |
| 192.168.4.211 | GitLab SSH `git.geekstyle.net` :22 (pool `git-ssh`, + IPv6 `<prefix>::cafe:200`) |
| 192.168.4.212–220 | Available |

IPv6 (pool fd00:14::200–220 since 2026-11-08, VLAN 14 ULA; was fd00::200–220): fd00:14::200 ingress-nginx, fd00:14::201 Portainer, fd00:14::202 Grafana, fd00:14::210 Prometheus, all pinned with `metallb.io/loadBalancerIPs`. See `network/README.md`.

## AI Services (in-cluster)

Self-hosted coding-LLM + translation stack, namespace `ai-services`. Manifests and full benchmarks in the repo under `ai-services/`. Exposed via ingress-nginx (not dedicated MetalLB IPs).

| Component | Node | Access | Notes |
|---|---|---|---|
| Ollama (CPU) | k3-node4 | in-cluster | `qwen2.5-coder:3b` Q4_K_M (~4 GB loaded) |
| RKLLaMA (NPU) | k3-node4 | in-cluster | privileged, 3 NPU cores; `deepseek-coder:1.3b-npu` + `qwen2.5-coder:3b-npu` |
| LiteLLM proxy | k3-node3 | `http://ai.geekstyle.net` | OpenAI-compatible, Bearer auth; routes CPU↔NPU |
| LibreTranslate | k3-node2 | `http://translate.geekstyle.net` | ✅ back online 2026-09-26 (node2 rebuilt) |
| Open WebUI | float | `https://chat.geekstyle.net` | Browser chat UI, backed by LiteLLM |

**NPU is enabled** (RK3588 6 TOPS, 3 cores). Benchmark finding: NPU throughput is bandwidth-bound by model size — `deepseek-coder:1.3b-npu` (1.37 GB) = **9.0 tok/s, 53% faster than CPU** (recommended); the larger `qwen2.5-coder:3b-npu` (3.5 GB) saturates LPDDR5 and trails CPU at 4.3 tok/s.

## Cloudflare Tunnel + public GitLab (2026-09-27)
- geekstyle.net moved to its own Cloudflare account **GeekStyle** (from shared "Monky"; registrar Squarespace, NS `ace`/`annalise`). API token (user-scoped, account + "all zones from GeekStyle") in node1 `~/.cloudflare-api`; helper `~/bin/cf METHOD PATH [json]` (`{account}` placeholder); zone/tunnel ids in `~/.cloudflare-zone`.
- Tunnel **k3s-geekstyle** (remotely managed): `cloudflared` Deployment ×2 in ns `cloudflared` (repo `cloudflare/`), QUIC to SJC, token in Secret `cloudflared/tunnel-token`. Runbook: `cloudflare/README.md`.
- Zone: SSL Full, Always HTTPS, min TLS 1.2. Records: `scm` CNAME → tunnel (proxied); pre-existing `wp` (proxied A) + Squarespace `_domainconnect`.
- **GitLab = https://scm.geekstyle.net** (gitlab.geekstyle.net retired): `listen_https=false`, real IP from `CF-Connecting-IP` (trusted 10.42.0.0/16), sign-up off, **admin 2FA required** (48 h grace). Verified from the internet: TLS OK, http→https, authenticated `git clone`, CI job reaches `$CI_SERVER_URL`. Git SSH (2222) internal only; CF free plan 100 MB body cap.
- **Gotcha — stale LAN DNS:** OPNsense Unbound (it IS the resolver on 192.168.4.1/1.1/1.2 :53; dnsmasq only :53053) kept geekstyle.net pinned to the old **Google Cloud DNS** NS (`ns-cloud-b*.googledomains.com`), which still serve an old zone copy — prefetch refreshes it and OPNsense **persists the cache across restarts**. Fix: set Unbound general `cacheflush=1`, reconfigure + restart, set back to 0 (API `unbound/settings/set`). Consider deleting the old DNS zone at Squarespace/Google so it can't recur.
- **Zitadel** (repo `zitadel/`) at https://auth.geekstyle.net — v4.15.3, own Postgres 17 (`zitadel-db`), nightly pg_dump 01:45 (restore-tested), masterkey in Secret + node1 `~/.zitadel-masterkey`. Tunnel: `^/ui/v2/login` → zitadel-login:3000, rest → zitadel:8080 **h2c**. Google federated (instance IdP, auto-create/link by email); password logins off; MFA forced for local accounts only. Project **homelab** (roles admin/dev) with role+project checks → no token without a grant. Owner account = the owner (IAM_OWNER, ORG_OWNER, homelab admin); chart's default `zitadel-admin` deactivated; automation via machine `iam-admin` PAT (Secret `iam-admin-pat`). IDs in node1 `~/.zitadel-ids`.
  - Gotcha: with the chart `initJob` disabled, setup fails (`eventstore.events2 does not exist`) — use `initJob.command: zitadel` when DB/user are pre-created.
- **GitLab SSO**: OmniAuth openid_connect → Zitadel ("geekstyle (Google)"), creds from Secret `gitlab/gitlab-oidc` (envFrom), auto-link by email, new users blocked until approved. Verified 2026-09-27 (linked to existing `mdella`, 2FA on). Visibility: group `homelab` public (first project will be public); **Restricted visibility levels = Public** (admins only can make things public; `/explore`, user profiles and the users API need sign-in). Anonymous visitors see only the group landing page + public projects by direct link. `root` **blocked** (unblock via rails console for break-glass: `User.find_by(username:'root').activate`).
- **Cloudflare Access**: team `geekstyle-007.cloudflareaccess.com`, login method "Zitadel (geekstyle)" (OIDC); apps `hermes.geekstyle.net` (12h session), `paperclip.geekstyle.net`, `luna.geekstyle.net`, `baltar.geekstyle.net` (own IdP "Zitadel (baltar)"), `cheshire.geekstyle.net`, `blog.geekstyle.net/ghost`; policy = owner email (luna: allowed emails), 7-day sessions unless noted.
- **Hermes dashboard** https://hermes.geekstyle.net → `hermes-dashboard.hermes.svc:9119` (was node1:9119 until the 2026-10-11 k3s cutover): Access + dashboard OIDC (Zitadel public client/PKCE) + password break-glass.
- **Ghost** https://blog.geekstyle.net (2026-09-27): tunnel → ingress-nginx → ghost; `url` env set to https (closes the old TLS checklist); `/ghost` admin behind Access, `/ghost/api/content` Access bypass. Upgraded **6.30 → 6.65.0** 2026-09-27 (dump + snapshots first; MariaDB 10.11 OK). Owner account was placeholder `ghost@example.com` → reset to owner's Gmail. No SMTP → `security__staffDeviceVerification=false` (login codes couldn't be emailed). Stale `blog`/`gitlab` lines removed from node1/node3 `/etc/hosts` (jellyfin/ai/translate kept — LAN-only names).
- **Grafana SSO** (2026-09-27): generic_oauth → Zitadel, homelab admin→GrafanaAdmin / dev→Editor / else denied; LAN-only http://192.168.4.202 (Zitadel app devMode for the http redirect); values `prometheus/grafana-oidc-values.yaml` (helm rev 6, --reuse-values). Note: `alerting-values.yaml` (Discord) is still **not deployed** — waits for Secret `alertmanager-discord`.
- **Open WebUI SSO** (2026-09-30): auth turned ON (was WEBUI_AUTH=false), Zitadel-only login, admin@localhost → owner email (merge), image pinned (v0.11.4 since 2026-10-08, was v0.9.5), Recreate. LAN-only http://chat.geekstyle.net (Zitadel app devMode).
- **OpenBao rebuilt 2026-10-05**: was sealed ~2026-07-22→10-05 unnoticed (nothing consumed it; original Shamir keys lost). Wiped (PVCs deleted) and re-initialised on **2.7.1 / chart 0.30.2** with **static auto-unseal** (Secret `openbao/openbao-static-seal`, 64 hex chars, no newline), recovery keys 5/3; seal key + recovery keys stored off-site by the owner; node1 copies shredded. **Admin = Zitadel OIDC** (role/policy `admin`, owner email, localhost tunnel); initial root token **revoked 2026-10-07** (regenerate with 3 recovery keys if ever needed). KV v2 `secret/`, kubernetes auth, policies `external-secrets` (read `secret/k8s/*`) and `test-suite`; test job uses k8s auth (15/15). Auto-unseal verified by deleting a pod. Old `openbao-test-token` (old root token) deleted.
- **External Secrets Operator 2.11.0** (repo `external-secrets/`): ClusterSecretStore `openbao` validated; sync + deny tests pass. Migrating existing app Secrets is the next step.
- Cleanup 2026-09-30: stale galera-1 local-path PVs already gone (local-path reclaimed them once node2 returned); pre-upgrade Longhorn snapshots deleted; `root/runner-smoke-test` kept as the GitLab runner canary. `default/kbench-pvc` (April benchmark, old node2 disk) deleted.
- **Luna** https://luna.geekstyle.net (2026-10-07): second Hermes = profile `luna` (headless, chat-only tools, Honcho workspace `luna`) via the gateway's OpenAI API server `hermes-api.hermes.svc:8642` `/p/luna/v1` (was 192.168.4.101:8642 before the 2026-10-11 cutover) (luna-only key) ← bridge sidecar ← Open WebUI in ns `luna` (Zitadel project `luna`, per-user memory via X-Hermes-Session-Key) ← Access. Repo `luna/`. Open WebUI **v0.12.0** since 2026-10-11/12 (luna + cheshire; chat.geekstyle.net still v0.11.4). Earlier: v0.11.4 (both instances upgraded 2026-10-08 from v0.9.5 after webui.db backups `webui.db.bak-pre-0.11.4-20261008`; data intact; `ENABLE_OAUTH=true` pinned). Second Luna user added 2026-10-08 (pre-created Zitadel user + luna grant + Access email). Luna uses the same Anthropic key as Mickey (copied 2026-10-08 after the owner rotated Mickey's). A transient CDN reset during the multi-GB pull caused ImagePullBackOff — pre-pull with crictl. node2 also has a netbird DNS resolver on wt0 (momentary 'lookup … Try again' seen once).
- **Paperclip** https://paperclip.geekstyle.net: Access + own login (sign-up off); exposure stays `private` (public refuses embedded PG). Native OIDC after upstream PR #3040.

## Honcho — agent memory (added 2026-09-24)

Self-hosted [Honcho](https://github.com/plastic-labs/honcho) v3.7.0 in namespace `honcho`; full details in repo `honcho/README.md`.
- **Access:** netbird peers `http://100.101.160.239:8800` (or node2 `100.101.47.92`, node3 `100.101.7.201`, node4 `100.101.238.181`); LAN `http://192.168.4.101:30800`. API, JWT required.
- **Web UI (Hombre):** `http://100.101.160.239:8801` over netbird, `http://192.168.4.101:30801` on the LAN; login `admin`, password in secret `hombre-secrets`. Built locally, pinned to node1.
- **Models:** deriver + summary = Mac Studio `qwen3-coder-next` (llama-server :8080); dialectic + dream = `claude-sonnet-5-5` (Anthropic key in secret `honcho-secrets`; no local patch since 3.7.0); embeddings = in-cluster Ollama `nomic-embed-text` (768 dims).
- **Backup:** nightly 01:30 UTC `pg_dump` → Longhorn PVC `honcho-backups`, 14 days, restore-tested (SeaweedFS S3 was down).
- **Gotchas:** tokens with `--expires` are rejected (string `exp` vs PyJWT) → issue non-expiring, workspace-scoped tokens; rotate by changing `AUTH_JWT_SECRET`. Migrations create `vector(1536)` → the API init container runs `configure_embeddings.py --yes`. Conclusions appear ~30 min after a short chat (deriver batching).
- **netbird + NodePorts:** netbird's firewall drops traffic that kube-proxy forwards to pods, so NodePorts time out over netbird while host ports work. Honcho uses a host-network `socat` DaemonSet on :8800. Same would apply to any future service exposed to netbird.
- All four nodes are netbird peers: node1 100.101.160.239, node2 100.101.47.92 (since 2026-09-26), node3 100.101.7.201, node4 100.101.238.181. The relay DaemonSet runs on all four.

## Hermes Agent — "Sorcerer Mickey" (added 2026-09-24)

Personal AI assistant; full notes in repo `hermes/README.md`.
- **Since 2026-10-11 runs in k3s namespace `hermes`** (manifests `hermes/k8s/`): image `hermes-image:0.21.6-…` (upstream v0.21.6 + local patches). Gateway+dashboard pod and `signal-cli` pod on node2; `sbx-cheshire`/`sbx-luna` (SSH tool sandboxes), `hermes-render`, `mac-studio-relay` on node3. Services (ClusterIP): `hermes-api:8642`, `hermes-dashboard:9119`, `signal-cli:8093`. Timers are CronJobs. Live state on PVC `hermes-state` (node1 `~/.hermes` is stale). node1 host units `hermes-gateway`/`signal-cli`/`hermes-dashboard` stopped + disabled; rollback `hermes/k8s/rollback.sh`. signal-cli kept off node3 (NetworkPolicy gap, see TODO).
- Original host install (2026-09-24 → 2026-10-11, k3-node1): Hermes v0.21.4 as `ubuntu`, model `claude-sonnet-5-5` (Mac Studio Ollama selectable via provider `mac-studio`), memory = Honcho workspace `hermes` (via `127.0.0.1:8800` relay).
- CLI (`hermes chat` over SSH): full tools. **Signal** (dedicated number via `signal-cli` 0.14.8 on `127.0.0.1:8093`): DM with pairing + group "Disney Gang 2025", **chat-only tools** (no terminal/files — node1 has kubectl admin + passwordless sudo).
- Group wake-up: @-mention or addressed by name (regex `signal.mention_patterns`, needs local patch `hermes/patches/`, re-apply after `hermes update`).
- Services (host install, until 2026-10-11): `signal-cli.service`, `hermes-gateway.service` (system units; now stopped + disabled). ~500 MB RSS total on node1.
- Gotchas: Honcho JWT must be `apiKey` in `honcho.json` (Hermes treats netbird/LAN URLs as local and ignores env keys); signal-cli needs Java 25 + ARM64 libsignal from exquo/signal-libs-build; web search needs `ddgs`.

## Public IPv6 access — ping + SSH (added 2026-09-25)

Nodes get SLAAC global addresses from the OPNsense LAN (Starlink-delegated /64, **prefix can change**).
- **OPNsense** (192.168.1.1, managed via API key in `~/.opnsense-api` on node1, 0600):
  - alias `k3s_nodes_v6` — type *Dynamic IPv6 Host*, interface LAN, content = the 4 nodes' SLAAC host IDs (`::xxxx:xxff:fexx:xxxx`, EUI-64 from MAC, stable) → follows prefix changes automatically.
  - alias `k3s_cluster` → `k3s_nodes_v6` (old static `…22b9:7c0c::f:10x` entries removed; that prefix is no longer on the LAN).
  - rules (WAN/Starlink, in, IPv6, source any): ICMPv6 type 128 (echo request) → `k3s_cluster`; TCP 22 → `k3s_cluster`.
  - config backup before the change: `~/opnsense-backups/config-before-ipv6-20260925.xml` on node1 (not in repo — contains secrets).
- **Nodes: SSH keys-only** — `/etc/ssh/sshd_config.d/00-hardening.conf` (PasswordAuthentication/KbdInteractive no, PermitRootLogin no, MaxAuthTries 4). `00-` so it beats `50-cloud-init.conf` (sshd: first value wins). node2 got it at rebuild (cloud-init).
- **Fixed 2026-09-26 — dead IPv6 gateway on nodes:** `/etc/netplan/01-network.yaml` had `::/0 via fd00::1` (and `fd00::1` as DNS). Nothing answers at fd00::1, so the default route was ECMP over {fd00::1 (FAILED), router fe80 (RA)} hashed per destination → replies to ~half of outside hosts silently dropped (also the earlier ghcr.io IPv6 pull failures on node1). Removed on nodes 1/3/4 (backup `/root/01-network.yaml.bak-20260926`); node2 rebuilt without it. IPv6 default now comes from RA only. Don't re-add a static `::/0` (the guide §3.2 template still has it — skip those lines).
- **2026-10-24:** alias `git_ssh_v6` (Dynamic IPv6 Host, LAN, `::cafe:200` = MetalLB gitlab-ssh) + WAN rule seq 210: IPv6 TCP 22 → git.geekstyle.net (GitLab SSH, see gitlab/README.md "Git over SSH").
- Test from outside over IPv6 (e.g. the Ziti controller): `ping -6 <node>`; `ssh ubuntu@<node-v6>`.

## k3-node2 rebuild — failed NVMe replaced (2026-09-26)

Rebuilt unattended from node1 over the BMC; runbook for any future node rebuild:
- **BMC** Turing Pi 2.5.1, fw **2.72.0** since 2026-12-31, on DHCP with a reserved address (static 2026-12-28 to 12-31 because of BMC-Firmware#312, fixed in 2.71.1) (**community fork** excavador-turing/BMC-Firmware, not Turing Pi's; API 1.1, 2.59.0 before that; 2.3.4 before the 2026-11-19 upgrade; details in `bmc/README.md`) at `192.168.1.223` (`turingpi.local`). (change the factory login if not done).
  - node1 reaches the BMC through OPNsense (works as of 2026-12-28). It couldn't in 2026-09 (asymmetric path → pf drops after handshake); the workaround then was a temporary on-link address on node1:
    `sudo ip addr add 192.168.1.250/32 dev eth0; sudo ip route add 192.168.1.223/32 dev eth0 src 192.168.1.250` (remove afterwards).
  - `tpi` **3.4.0** on all four nodes since 2026-12-28 (same fork; 1.0.7 can't change anything on this firmware). Install, certificate pin and script logins: `bmc/README.md`. Use `--password-file`, not `TPI_PASSWORD=…`.
  - **Gotcha:** after `tpi flash` the node's USB stays in **Flash** mode → it sits in maskrom and never boots (node2 had been stuck like this). Fix: `tpi usb device -n 2`, then power off/on.
- **Image:** Joshua-Riek ubuntu-rockchip **v2.4.0** `ubuntu-24.04-preinstalled-server-arm64-turing-rk1.img.xz` (same u-boot/kernel as the other nodes). Pre-seeded the image's `CIDATA` (cloud-init NoCloud) partition before flashing: hostname, static netplan (MAC match `06:8f:86:bd:ec:28` → eth0, 192.168.4.102/22 + fd00::102, **no** `::/0 via fd00::1`), user keys only (no password SSH, NOPASSWD sudo, random console password kept on node1 `~/node2-rebuild/console-password`), sshd hardening, k8s modules/sysctl, multipath blacklist, registries.yaml, /etc/hosts. Files kept in `~/node2-rebuild/` on node1.
  - RK1 MAC = SLAAC EUI-64 host ID with the U/L bit flipped (node2 `::48f:86ff:febd:ec28` → `06:8f:86:bd:ec:28`).
- **Flash:** `tpi flash -n 2 -i <img> --sha256 …` — 4.5 GB raw took 13 min incl. CRC verify.
- **First boot:** unattended-upgrades runs a full upgrade (~20 min) holding the dpkg lock; then packages (avahi, libnss-mdns, open-iscsi, nfs-common, multipath-tools, jq, curl), reboot, `echo y | sudo ubuntu-rockchip-install /dev/nvme0n1` (prompts y/N!), reboot → root on `nvme0n1p2`, already full size (938G).
- **Cluster side (before join):** `k3s etcd-snapshot save`; `etcdctl member remove <old node2 id>` (etcdctl v3.7.2 now in `/usr/local/bin` on node1); `kubectl delete node k3-node2`; delete stale Longhorn replicas on node2 → Longhorn drops its node CR.
- **Join:** node3's `/etc/rancher/k3s/config.yaml` with `node-name: k3-node2`, `INSTALL_K3S_VERSION=<current cluster version>` (was v1.35.3+k3s1 at the time). system-upgrade-controller then runs its same-version plan once (cordon → uncordon, first pod may Error — harmless). Labels re-added: `node.longhorn.io/create-default-disk=true`, `mariadb-galera=true`.
- **netbird:** re-enrolled 2026-09-26 (setup key from self-hosted https://netbird.cstone.com), `k3-node2.cstone.to` = 100.101.47.92, v0.79.0.
- **Ziti edge router** re-enrolled 2026-09-26: `ziti edge re-enroll edge-router k3-node2` on the controller (keeps id `fcI4IhfXwi` + `public` roles), node1's `/opt/ziti/router/config.yaml` with node names swapped and the dead `22b9:7c0c` SAN dropped, `ziti router enroll … --jwt`, `ziti-router.service`. Links node2→ctrl-router and node2→node1 up; terminators for all 5 services. Works because routers dial *out* to ctrl-router over IPv6; `k3-nodeN.cstone.com` DNS still points at the dead `22b9:7c0c` prefix (only matters for inbound links/edge clients dialing the node directly).
- **Left over:** stale Released local-path PVs `mariadb-storage-1` / `pvc-102c8cb9…` (old Galera-1, now on node4) — cleaned up by 2026-09-30 (none Released any more).

## External Inference (off-cluster)

**Mac Studio** (not the owner's; hostname `<mac-studio-host>` below, the real name is in the owner's private notes) — external Ollama host, complements the in-cluster Ollama on k3-node4. Beefier box for large models.

| Detail | Value |
|---|---|
| Endpoint | `http://<mac-studio-host>:11434` (reached over tunnel, ~50–90 ms RTT) |
| Access | SSH `mdella@<mac-studio-host>` (use `-o BatchMode=yes` — else it falls to a password prompt and trips MaxAuthTries); API is plain HTTP (no TLS) |
| Version | Ollama **0.34.3** (Homebrew formula, `/opt/homebrew/bin/ollama`); upgrade as `sudo su - jax` then `brew upgrade ollama` + `sudo launchctl kickstart -k system/com.ollama.serve` |
| Service | launchd **system daemon** `com.ollama.serve` — persistent across reboots; env baked into its plist: `OLLAMA_HOST=0.0.0.0:11434`, `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_CONTEXT_LENGTH=65536`, `OLLAMA_NUM_PARALLEL=2`, `OLLAMA_MAX_LOADED_MODELS=1`, `OLLAMA_KV_CACHE_TYPE=q8_0`, `OLLAMA_MODELS=/Users/Shared/ollama/models` (as read from the plist 2026-10-28; the 2026-09-22 multi-user tuning was 32768 × 4, backups `.bak-20260922`/`.bak-20260924`; plist `/Library/LaunchDaemons/com.ollama.serve.plist`; env changes need `launchctl bootout` + `bootstrap`, not just kickstart). **Caveat:** Ollama 0.34.1 forces `qwen3next` models to 1 slot — "architecture does not currently support parallel requests" — so those queue; other models get the configured slots (none installed now: the `qwen3-coder-next` tags were removed 2026-10-28 and `qwen3-next-abliterated` archived 2026-11-02) |
| Verified | 2026-09-17 — v0.34.1, `/api/tags` lists 9 models, bound `*:11434`; new pulls load-tested + benchmarked, redundant tags pruned (~55 GB reclaimed) |

Installed models (10 tags, 9 distinct, as of 2026-11-02, ~298 GB):

| Model | Size | Params / quant | Notes |
|---|---|---|---|
| `openbiollm-70b:latest` | 75 GB | 70.6B Q8_0 (llama) | biomedical |
| `gpt-oss:120b` | 65 GB | 116.8B MXFP4 (gptoss) | 131K ctx, tools + thinking (daily driver for chat; failed as a coding agent, benchmarks round 10) |
| `huihui_ai/gemma-4-abliterated:48b` | 33 GB | 48.7B Q4_K_M | vision + tools + thinking |
| `qwen3.8-abliterated:27b-q8` | 30 GB | 27.3B Q8_0 | vision + tools + thinking; ComfyUI image-prompt writer |
| `agentworld:35b-a3b-q4km` | 22 GB | 34.7B Q4_K_M (qwen35moe) | coding-agent candidate (benchmarks rounds 6–7); `hf.co/unsloth/Qwen-AgentWorld-35B-A3B-GGUF:UD-Q4_K_M` is a second tag on the same blob (removing it frees nothing) |
| `huihui_ai/qwen3-vl-abliterated:30b` | 20 GB | 31.1B Q4_K_M (qwen3vl) | **vision** + thinking (88 tok/s) |
| `qwen3.8:27b` | 18 GB | 27.8B nvfp4 (MLX engine) | Hermes' `default_model` |
| `qwen4:35b-a3b-nvfp4` | 36 GB | 35B-A3B MoE, MLX nvfp4 | `claude-local` default since 2026-12-29 (needs Ollama ≥ 0.40.21) |
| `qwen3.6:27b` | 18 GB | 27.3B Q4_K_M | previous `claude-local` default, kept as fallback (re-pulled 2026-10-15) |
| `medgemma:27b` | 17 GB | 27.4B Q4_K_M (gemma3) | **official current MedGemma, multimodal (Text+Image)**, 30 tok/s |

Removed 2026-10-28 (~137 GB): `qwen3-coder-next:q4_K_M` (52 GB) and `qwen3-coder-next:q8_0` (85 GB). The coder is served only by **llama-server :8080** now (its own GGUF in `/Users/Shared/llama-models/`, see below); anything asking Ollama for those tags gets "model not found".

Archived 2026-11-02 (~109 GB freed): `huihui_ai/qwen3-next-abliterated:80b-a3b-instruct` (48 GB, failed as a coding agent in benchmarks round 1) and the oMLX trial copy `gpt-oss-120b-mxfp4-bf16` (61 GB, round 10), copied sha256-verified to the external SSD `/Volumes/ExtSSD01/model-archive/` (restore steps in its `README.txt`), then removed. Restore by copying back to the internal disk: **don't point Ollama, llama-server or ComfyUI at the SSD**. macOS's privacy check (TCC "Removable Volumes") hangs LaunchDaemons that read an external volume ([mac-studio/external-ssd-tcc.md](mac-studio/external-ssd-tcc.md)). The SSD (Samsung 990 PRO 2 TB, APFS, unencrypted, ownership on, mounts at boot without login) is for cold archives and work run from SSH.

Pruned 2026-09-17 (~55 GB): `medgemma-27b-it:latest` (old import), `qwen3.6:27b` (older than 3.8; re-pulled 2026-10-15), `qwen3.8:27b-mlx` (dup digest), `qwen3-vl:8b` + `:8b-instruct` (superseded by 30b).

**Benchmark, new pulls vs pre-existing** (M3 Ultra 96 GB, cold load + 200-tok gen, `/api/generate`):

| Pair | Load | Gen tok/s | Takeaway |
|---|---|---|---|
| qwen3-vl **30b** (new) | 12.2s | **87.9** | ~same gen speed as 8b for ~4× params — clear win |
| qwen3-vl 8b (pruned) | 4.8s | 84.8 | |
| medgemma **:27b** Q4 (new) | 11.4s | **30.0** | +38% faster than old Q8 + multimodal + current version |
| medgemma-27b-it Q8 (pruned) | 8.1s | 21.7 | |
| coder **q8_0** (new) | 27.1s | 53.6 | higher-precision, ~11% slower gen than q4 |
| coder q4_K_M (removed 2026-10-28) | 33.6s | 60.5 | faster; the coder moved to llama-server |

(Prompt-eval t/s omitted — prompts were only ~27 tokens, too small to be a stable measure; gen tok/s is the reliable metric.)

**Quality eval (2026-09-17, temp 0 greedy, single run).** Coder = pass@1 with hidden test cases (code executed); Medical = accuracy on multiple-choice, easy tier (textbook facts) + hard tier (clinical vignettes):

| Contest | Easy tier | Hard tier | Verdict |
|---|---|---|---|
| coder `q4_K_M` | 8/8 | 8/8 | **q4 is the default** — no q8 advantage found across 16 problems, and it's faster + 33 GB smaller |
| coder `q8_0` | 8/8 | 7/8 (real bug in an expr-parser) | keep only if you want the option; evidence doesn't justify it as default |
| `medgemma:27b` | 15/15 | 15/15 | **medgemma is the medical daily driver** — perfect 30/30 at 4× smaller and ~2× faster than the 70B |
| `openbiollm-70b` | 15/15 | 14/15 (missed inferior-MI artery) | keep as a second opinion |

Caveat: single greedy run on modest sets — read q4>q8 and medgemma>openbiollm as "no gap / slight edge," not proof. Harness in the repo history if a re-run is wanted.

**Concurrency test (2026-09-22, NUM_PARALLEL=4, 200-tok gen each, warm):**

| Model | n=1 | n=2 | n=4 | n=8 | Behavior |
|---|---|---|---|---|---|
| `qwen3-coder-next:q4_K_M` aggregate t/s | 63 | 64 | 60 | 60 | **serialized** (qwen3next forced to 1 slot): worst latency 3→6→13→27 s |
| `gpt-oss:120b` aggregate t/s | 67 | 95 | 122 | 122 | **batched**: 4 slots, 1.8× total throughput; per-user drops 69→31 t/s; n=8 = two waves of 4 |
| coder on Ollama **0.34.3** (upgraded 2026-09-22) | 64 | 63 | 63 | 63 | still serialized — same `qwen3next` 1-slot warning |
| coder on **llama.cpp `llama-server` b10964** `--parallel 4 -c 131072 -fa on -ctk/-ctv q8_0` | 61 | 91 | 121 | 125 | **batched**: 4×32K slots, worst latency at n=4 6.6 s (vs 12.7 s Ollama) |

llama-server notes: Ollama's own GGUF blob for qwen3next does **not** load in upstream llama.cpp (`tensor 'blk.0.ssm_dt.bias' not found` — Ollama re-lays-out the tensors), so it uses the official `Qwen/Qwen3-Coder-Next-GGUF` Q4_K_M split (4 files, 48.4 GB) at `/Users/Shared/llama-models/qwen3-coder-next-q4/`. llama.cpp via `brew install llama.cpp` (jax). Output verified coherent. ~47 GB RSS; **not running persistently** — it sits outside Ollama's `MAX_LOADED_MODELS` accounting, so running both risks OOM on the 96 GB box.


### Multi-user coder: llama-server on the Mac Studio (added 2026-09-22)

The coder runs as a second engine next to Ollama because Ollama serializes `qwen3next`.

| Detail | Value |
|---|---|
| Endpoint | `http://<mac-studio-host>:8080/v1` (OpenAI-compatible, model id `qwen3-coder-next`; no auth, same as Ollama) |
| Service | launchd system daemon `com.cstone.llama-server` (runs as jax), plist in repo `mac-studio/flux2/com.cstone.llama-server.plist`, log `/Users/Shared/llama-models/llama-server.log` |
| Engine / model | llama.cpp b10964 (`brew install llama.cpp`); official `Qwen/Qwen3-Coder-Next-GGUF` Q4_K_M split in `/Users/Shared/llama-models/qwen3-coder-next-q4/` |
| Settings | `--parallel 4 -c 262144` (4×64K, raised from 4×32K on 2026-09-23 — Qwen Code's base prompt is ~17K; cost +1.6 GB), `-fa on -ctk/-ctv q8_0`, `--sleep-idle-seconds 300`, `--metrics` |
| Memory | 48.8 GB loaded (47.2 at 32K slots); **0.2 GB asleep** after 5 idle min; wake 3 s warm / ~25–50 s cold |

**Memory sharing with Ollama.** Ollama cannot see llama-server's memory: loading `gpt-oss:120b` while the coder was awake pushed swap 0.9→11.6 GB in 30 s (test aborted). Sharing works by time: both engines unload after 5 idle minutes. While the coder is awake, only Ollama models up to ~35 GB are safe alongside it (`qwen3-vl:30b`, `qwen3.8:27b`, `medgemma:27b`, `gemma-4:48b` borderline at 33 GB). **Not safe** alongside: `gpt-oss:120b` and `openbiollm-70b`.

**Agent CLI on k3-node1 (in progress, 2026-09-23):** planning notes in repo `node1-coder-cli/` (endpoint facts, CLI choice, install, test plan, open questions). Verified from node1: `:8080` reachable over netbird, OpenAI tool calling works.

For large jobs use `/usr/local/bin/ai-mem` on the Mac (source in repo, `mac-studio/flux2/ai-mem`):
- `ai-mem status` shows what holds memory
- `ai-mem big` stops llama-server so Ollama can load a large model
- `ai-mem coder` unloads Ollama models and restarts llama-server

Tested: `big` then gpt-oss loaded cleanly (53 s cold), `coder` then back to 47 GB with no swap growth. After `big`, the coder stays stopped until `ai-mem coder` or a reboot. Non-interactive SSH has no `/usr/local/bin` in PATH, so use the full path there.

### FLUX.2 text-to-image on the Mac Studio (added 2026-07-04)

Runs **FLUX.2 [dev] Q8_0 GGUF** + Turbo LoRA via ComfyUI (headless, MPS), reachable from a laptop's Claude Code as an MCP tool. Full setup + `flux2_mcp.py` in repo under `mac-studio/flux2/`.

| Detail | Value |
|---|---|
| Engine | ComfyUI 0.22.0 (app-bundled server + venv) on the Mac; base path `/Users/jax/Documents/ComfyUI-v1` |
| Model | `flux2-dev-Q8_0.gguf` (34.5 GB, `city96/FLUX.2-dev-gguf`) via `ComfyUI-GGUF` node — **fp8 does NOT work on MPS**, GGUF→bf16 does |
| Endpoint | ComfyUI bound to netbird IP `100.101.193.15:8199` (not LAN/public) |
| Laptop route | laptop → `k3-node1:8199` (socat systemd forwarder) → netbird → Mac. node1, node3 and node4 are all netbird peers (verified 2026-09-24); the forwarder lives on node1 |
| Client | `flux2_mcp.py` stdio MCP server; `claude mcp add flux2 -- uv run ~/flux2_mcp.py` |
| Perf | ~2–3 min per 1024² image (8-step turbo). No auth on ComfyUI — trusted-LAN only. |

---

## GitLab upgraded 19.2.0 → 19.3.3 and pinned (2026-09-27)
- Path per https://docs.gitlab.com/update/upgrade_paths/ — 19.2 is a required stop, so 19.2.0 → **19.2.7** (latest patch) → **19.3.3**. Required stops in 19.x: 19.2, 19.5, 19.8, 19.11 (always the latest patch of each). Check `batched_background_migrations` are all finished (status 3/6) before each hop.
- Image now pinned `gitlab/gitlab-ce:19.3.3-ce.0` (superseded: **19.4.1-ce.0** since 2026-10-09, see end of file), `imagePullPolicy: IfNotPresent` (was `:latest` + Always → any pod restart could jump versions and run migrations unplanned). Repo `gitlab/gitlab.yaml` matches.
- Pre-upgrade backup on node1 `~/gitlab-backups/` (0700): `pre-19.3-20260927_gitlab_backup.tar` + `gitlab-secrets.json` + `gitlab.rb` (sha256-verified), plus Longhorn snapshot `gitlab-pre-19-3-20260927` of `gitlab-data`.
- Gotcha: `kubectl cp`/`exec cat` of binary files >~1 MB drops mid-stream (websocket 1006) on k3s 1.37 — copy in base64 chunks (`dd skip=N | base64`) and verify sha256.
- gitlab-runner: chart 0.92.2 = runner **19.3.2** (upgraded 2026-09-27 from 0.88.2/18.11.2; superseded: chart 0.93.0 / runner 19.4.0 since 2026-10-09): `helm upgrade gitlab-runner gitlab/gitlab-runner -n gitlab --version 0.92.2 --reset-then-reuse-values` (keeps runnerToken). Keep runner minor ≤ GitLab minor.
- **Runner smoke test 2026-09-27** (project `root/runner-smoke-test`, first CI job ever run here) found two latent config bugs, now fixed in `gitlab/gitlab-runner-values.yaml` (`runners.config`):
  - no `kubernetes.io/arch = "arm64"` node_selector → executor pulled the **x86_64** helper image → ImagePullBackOff (`runner_configuration_error`).
  - no `clone_url` → jobs cloned from `external_url` `gitlab.geekstyle.net`, which doesn't resolve in-cluster → set `clone_url = "http://gitlab.gitlab.svc.cluster.local"`.
  - Still true: jobs can't resolve `gitlab.geekstyle.net` (so `$CI_SERVER_URL`/`$CI_API_V4_URL` fail inside jobs). Use the in-cluster URL, or add a CoreDNS rewrite if a pipeline needs the external name.
    - **Update:** superseded the same day by the move to `external_url` **https://scm.geekstyle.net**, which does resolve in-cluster — CI jobs reach `$CI_SERVER_URL` (see the GitLab line near the top). `clone_url` stays in-cluster anyway, to keep clones off the Cloudflare round trip.
  - Pipeline #3 passed: clone + checkout + aarch64 alpine job + in-cluster HTTP 200, ~11 s.

## k3s 1.37.1 → 1.37.2 patch upgrade (2026-11-20)
- **Why:** containerd 2.3.4 → 2.3.7-k3s1, flannel 0.28.10, runc 1.4.2, CoreDNS 1.14.7, etcd v3.7.1-k3s3 (unchanged); k3s v1.37.2+k3s1 released 2026-11-03 (stable and latest channel).
- **Before:** all nodes Ready, all Longhorn volumes healthy, Galera ready, OpenBao unsealed; on-demand etcd snapshot `pre-v1372-20261120-k3-node1-…` on node1 (66 MB), also copied to node2 `~/etcd-snapshots/` (sha256 matched).
- **Method:** just bumped both system-upgrade Plans to `v1.37.2+k3s1`. Order: node3 → node1 → node2, then node4 (agent Plan waits for the servers). Under 3 minutes in all; each node cordoned and uncordoned by the controller.
- **After:** all four nodes v1.37.2+k3s1 / containerd 2.3.7-k3s1, etcd ok, Longhorn healthy, Galera ready, OpenBao active, scm/blog/auth/argocd/chat 200, git-ssh LB answering. Leftover upgrade pods show `Unknown` (their node restarted k3s under them); the Jobs are Complete.
- `k3s etcd-snapshot save` warns `Unknown flag --node-ip found in config.yaml, skipping` — harmless (the subcommand ignores server-only flags).

## k3s 1.37.0 → 1.37.1 patch upgrade (2026-10-07)
- **Why:** security hardening (anonymous access to the supervisor router — spegel/pprof/metrics — is now rejected, #14701; stricter CA-hash validation on join, #14705), the compressed-etcd-snapshot restore fix (#14528), etcd v3.7.1-k3s3, Kubernetes v1.37.1, containerd 2.3.4 / runc 1.4.2.
- **Pre-check:** all 4 nodes Ready, `readyz` etcd ok. Snapshot `pre-v1371-20261007` on node1 (`k3s etcd-snapshot save`).
- **Method:** manual binary swap — `k3s-arm64` from the GitHub release, sha256 checked against `sha256sum-arm64.txt` on each node (`a1561ca4…741a`), installed over `/usr/local/bin/k3s`, `systemctl restart` one node at a time: node2 → node3 → node1 (servers), then node4 (`k3s-agent`). Each was Ready on v1.37.1 with etcd ok within ~10 s before the next. Service files, env files and `config.yaml` untouched.
- **Then the Plans:** both system-upgrade Plans still pinned `v1.37.0+k3s1` — left like that, a Plan re-evaluation could roll the nodes back. Patched both to `v1.37.1+k3s1`; the controller ran one pass (cordon → k3s-upgrade saw the identical binary → uncordon, 14–65 s per node) and both Plans report Complete at v1.37.1-k3s1. **Next time, just bump the Plans** (see Useful Commands) — or if swapping binaries by hand, bump the Plans straight after.
- **Rollback:** the previous binary is kept at `/usr/local/bin/k3s.v1.37.0` on every node (and the Plans would need setting back).
- **Gotchas seen:** k3-node2 has a new SSH host key since its 09-26 rebuild (verified from node1 over IPv4 before replacing the laptop's `known_hosts` entry); its `k3s.service` needed a `systemctl daemon-reload` (file rewritten at rejoin, never reloaded; ExecStart unchanged). `k3s etcd-snapshot save` warns "Unknown flag --etcd-snapshot-schedule-cron … skipping" — harmless (the subcommand reads config.yaml too).
- **Laptop access:** kubeconfig server changed from the IPv4 VIP `https://192.168.4.100:6443` (hangs: OPNsense 1.x→4.x forwarding bug) to `https://k3-node1:6443` (IPv6 via `/etc/hosts`; covered by the API cert's SANs). On macOS, kubectl/k9s also need **System Settings → Privacy & Security → Local Network** enabled for the terminal app, or every LAN connect fails with "no route to host".

## ghost-db-backup failures cleared (2026-10-07)
- The 9 `Error` pods were the 3 retained Failed jobs (`failedJobsHistoryLimit: 3`, `backoffLimit: 2` → 3 attempts each) from 09-23..09-25. Each attempt dumped and uploaded fine, then failed in the 30-day rotation step: with nothing old enough, `grep -v '^$'` exited 1 and `set -o pipefail` failed the job. Fixed by `fa7254c` (`|| true`), live in the cluster since 09-25 05:31Z; every run since has been Complete.
- Deleted the 3 Failed jobs (and their 9 pods). Checked every object in `ghost-backups`: 15 dumps, 09-24 → 10-07, all `gzip -t` clean, all end in `-- Dump completed`, 81 tables before the 09-27 Ghost 6.65 upgrade and 98 after. No failed backups to delete.
- Noted, not changed: the bucket holds nothing before 09-24, so older history is gone (check with the SeaweedFS upgrade/node2-rebuild window if it matters). A rotation error still fails a backup that already uploaded — consider making the rotation step non-fatal and pinning `amazon/aws-cli` instead of `:latest`.

## openclaw crashloop fixed (2026-09-26)
- Cause: `ghcr.io/openclaw/openclaw:latest` moved on (now 2026.9.6) while the PVC config was from 2026.2.25 → (1) "existing config is missing gateway.mode" → added `"gateway": {"mode": "local"}` to `~/.openclaw/openclaw.json` (backup `openclaw.json.bak-20260926-premode`); (2) "Auth profile store … requires legacy credential migration" → scaled to 0, ran `openclaw doctor --fix --non-interactive` in a one-off pod (same image/secret/PVC, `command: sleep`), scaled back (state backup `~/.openclaw/state.bak-20260926`).
- Running again; Discord bot @Cheshire connected; model anthropic/claude-sonnet-4-6.
- Doctor advisories left as-is: memory search wants OPENAI_API_KEY; gateway.auth.token plaintext in config; Discord groupPolicy "open"; gateway loopback-only (so the Ziti/MetalLB :18789 target stays closed — by design).
- **Recommendation:** pin the image tag instead of `:latest` so a pod reschedule can't silently jump versions again.

## Issues Fixed (2026-04-02)

### openclaw: 35-day CrashLoopBackOff
- **Root cause**: `multipathd` was intercepting Longhorn's iSCSI block devices (IET VIRTUAL-DISK), causing `Can't open blockdev` kernel errors and EIO on all filesystem writes. The ext4 journal was also dirty from constant crash cycling.
- **Fix**:
  1. Added blacklist to `/etc/multipath.conf` on all 4 nodes:
     ```
     blacklist {
         device {
             vendor "IET"
             product "VIRTUAL-DISK"
         }
     }
     ```
  2. `systemctl restart multipathd` on each node
  3. Ran `e2fsck -y /dev/sda` to replay dirty journal
  4. Removed stale `configMode` key from `/home/node/.openclaw/openclaw.json` (schema changed in newer version)
- **Watch for**: If any Longhorn volume shows EIO errors or `Can't open blockdev` in dmesg, check `fuser /dev/sda` from a privileged node pod — multipathd may have reclaimed the device.

### openclaw: MetalLB IP pending (37 days)
- **Root cause**: Service annotation requested dual-stack IPs (`192.168.4.203,fd00::203`) but service was `SingleStack` IPv4.
- **Fix**: Patched annotation to `metallb.universe.tf/loadBalancerIPs: 192.168.4.203`

### MariaDB (Ghost): Pending for 9 days
- **Root cause**: StatefulSet had a bug — explicit `volumes` entry pointing to static PVC `mariadb-data` (didn't exist), while `volumeClaimTemplate` correctly created `mariadb-data-mariadb-0`. VolumeMount also used wrong name `data`.
- **Fix**: Patched StatefulSet to remove explicit `volumes` entry and rename volumeMount from `data` → `mariadb-data`.

### Orphaned Longhorn instance managers
- **Root cause**: After Longhorn upgrade to v1.11.1 (12 days prior), two v1.11.0 instance managers were not cleaned up automatically.
  - `instance-manager-c7677f051429ad13feef7b6b...` on k3-node1 — consuming **9.1 GiB RAM** (caused 86% memory)
  - `instance-manager-9b57b00ff6c03ebbd4089a49...` on k3-node3 — consuming 223 MiB
- **Fix**: `kubectl delete instancemanager <name> -n longhorn-system` — k3-node1 memory dropped from 86% → 28%.

### MetalLB: upgraded from `main` to v0.15.3 (2026-04-03)
- Was running the floating `main` development branch tag — not a stable release.
- Applied `metallb-native.yaml` for v0.15.3; all 5 LoadBalancer IPs held without interruption.
- Migrated deprecated `metallb.universe.tf/*` annotations to `metallb.io/*` on openclaw and ghost services.

### Stale test pods
- Deleted: `bao-test`, `bao-inject-test`, `bao-inject-test2` from `default` namespace (leftover OpenBao sidecar injection tests).

### k3s version skew
- k3-node4 was on v1.34.3+k3s3, nodes 1-3 on v1.34.5+k3s1.
- **Fix**: Deployed `system-upgrade-controller` and upgrade Plans — all nodes now on v1.35.3+k3s1.

---

## Ghost Deployment Notes
- **URL**: https://blog.geekstyle.net — public via the Cloudflare Tunnel (TLS at Cloudflare) since 2026-09-27; `/ghost` admin behind Access. LB `192.168.4.204` is LAN-only.
- **Image**: `ghost:6.65.0-alpine` (pinned)
- **Database**: MariaDB 10.11.16 LTS (in-cluster, `ghost` namespace)
- **Content PVC**: `ghost-content`, 5Gi Longhorn
- **MariaDB PVC**: `mariadb-data-mariadb-0`, 1Gi Longhorn
- **Snapshots**: Longhorn RecurringJob `ghost-daily-snapshot` (03:00, retain 7) on both volumes; DB dump CronJob `ghost-db-backup` → SeaweedFS.
- ~~Enabling TLS via NAT port-forward + cert-manager~~ — obsolete (no NAT on Starlink CGNAT; the tunnel replaced it 2026-09-27).

### cert-manager ClusterIssuers
All registered with Let's Encrypt:
- `letsencrypt-staging` — use first to test
- `letsencrypt-prod` — use for production (HTTP-01)
- `letsencrypt-dns01` — Cloudflare DNS-01 (restricted CF DNS token), added 2026-10-08; used for LAN-only names (s3, registry)
- Email: `admin@geekstyle.net` (update if needed)

---

## Nodes resolve through OPNsense (2027-01-01)

All four nodes use the firewall's resolver (`192.168.4.1`, Unbound) instead of `1.1.1.1`, so they see its host overrides
(e.g. `bmc.geekstyle.net`). Set in the Ansible baseline (`netplan_dns`); CoreDNS forwards to the node's resolver, so pods
follow.

- The netplan file only takes effect at boot (the baseline never reloads networking: that can drop the kube-vip VIP). The
  running nodes were switched with `resolvectl dns eth0 192.168.4.1`, and CoreDNS was restarted.
- **The whole cluster now depends on Unbound.** If outside names fail everywhere, look there first. Way back on a node:
  `sudo resolvectl dns eth0 1.1.1.1`.
- Unbound drops private addresses in public records unless the domain is listed as a private domain. `geekstyle.net` and
  the second domain used for the Ziti router names are listed; any new one needs the same.

## Open Issues / TODO

- **2026-10-11 k3-node3 (and node4) do not enforce NetworkPolicies — root cause found 2026-10-12**: NetBird routing peers (node3, node4; masquerade on) mark new packets from 192.168.4.0/22 with fwmark 0x1bd22. Flannel VXLAN outer packets (node→node udp/8472) match, the mark survives decapsulation onto the inner pod packet, and its 0x10000 bit is kube-router's "allowed by policy" bit → the per-pod REJECT is skipped (proven with `nft monitor trace`). Fix planned: move NetBird routing to OPNsense (`turing-pi-k3/netbird/PLAN-opnsense-router.md`). Hermes signal-cli kept off node3 meanwhile.

### High Priority
- **Off-cluster backups to S3 (added 2026-11-04)**: Longhorn has **no backup target** (`backuptargets.longhorn.io/default` has no URL), so every snapshot (Ghost, openclaw, GitLab pre-upgrade, Hermes daily) lives on the same Longhorn replicas and won't survive losing the volume. Now that the NAS runs Garage S3 (`garage/`), move backups there over time: set a Longhorn backup target on a Garage bucket (credentials via OpenBao/ESO) and add `backup` RecurringJobs; point the GitLab backup CronJob and the app dumps (Ghost MariaDB still goes to SeaweedFS in-cluster) at Garage too.
- ~~**OpenBao no auto-unseal**~~ — static auto-unseal since 2026-10-05.

### Medium Priority
- ~~**MariaDB 10.4 EOL**~~ — Upgraded to MariaDB 10.11.16 LTS 2026-04-03. Dump-and-restore used (10.4→10.11 is too large a jump for safe in-place upgrade). Backup kept at `/home/ubuntu/ghost-db-backup-20260403.sql`.
- ~~**Deprecated MetalLB annotations**~~ — Fixed 2026-04-03. Migrated `metallb.universe.tf/*` → `metallb.io/*` on openclaw and ghost services.

### Low Priority
- ~~**Ghost image tag**~~ — pinned (`ghost:6.65.0-alpine`, 2026-09-27).
- ~~**Longhorn recurring snapshots**~~ — `ghost-daily-snapshot` covers `ghost-content` and `mariadb-data-mariadb-0`; `openclaw-daily-snapshot` covers openclaw. (Off-cluster Longhorn backups still not set up.)

---

## Useful Commands

```bash
# Node status + versions
kubectl get nodes -o wide

# All non-running pods
kubectl get pods -A --field-selector=status.phase!=Running

# Node memory/CPU usage
kubectl top nodes

# Longhorn volume health
kubectl get volumes -n longhorn-system

# Check multipathd holding a Longhorn device (run from privileged node pod)
fuser /dev/sda

# Future k3s upgrades — just update the version in both Plans:
kubectl edit plan k3s-server-upgrade -n system-upgrade
kubectl edit plan k3s-agent-upgrade -n system-upgrade

# OpenBao status
kubectl exec -n openbao openbao-0 -- bao status

# Ghost logs
kubectl logs -n ghost -l app=ghost --tail=50
```

### 2026-10-08 — user/admin split, GitLab Pages, Luna publishing
- **cheshire.geekstyle.net**: owner's personal 1:1 Hermes profile `cheshire` (Open WebUI, GitLab as owner, own Honcho workspace), repo `cheshire/`. Mickey (default) = Signal group assistant. hermes.geekstyle.net = admin console, Access session 12h.
- **GitLab Pages** at `pages.geekstyle.net/<ns>/<project>/` (namespace in path). Zitadel project **scm** now gates GitLab (moved out of homelab).
- **Luna**: two users; GitLab read via `luna-bot`; publishes public docs to `luna/docs` through the in-cluster `luna-publish` MCP (project-scoped token). Cron + image_gen toolsets (image provider key still missing).
- **SeaweedFS S3** (2026-10-08): load-test bucket removed; manual rebalance (balancer ignores servers with differing slot counts); per-identity keys (`hermes-cheshire`, `hermes-luna`, `owner`) + buckets `hermes-cheshire/luna/shared`; Cheshire & Luna have an S3 MCP tool (`hermes/mcp/s3_store.py`).
- **s3.geekstyle.net** (2026-10-08): HTTPS S3 via ingress + LE DNS-01 (ClusterIssuer letsencrypt-dns01, restricted CF DNS token); house → OPNsense HAProxy relay 192.168.1.20, netbird/cluster → 192.168.4.201 (public DNS-only record, private IP).
- **GitLab 19.4.2** (2026-10-14, CVE-2026-97229 fix; 19.4.1 since 2026-10-09) + runner 19.4.0 (chart 0.93.0); backup pre-19.4-20261009 on node1, Longhorn snapshot gitlab-data-pre-19-4-2.
