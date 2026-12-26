# GitLab

## Overview

GitLab CE (Community Edition) deployed as a single-pod omnibus installation on K3s.
Includes a Kubernetes-executor GitLab Runner for CI/CD pipelines (used, among other
things, to power scheduled pull-mirror jobs — a workaround for pull mirroring being an
EE-only feature), plus two runners on the Mac Studio: a macOS shell runner for jobs that
need macOS or its GPU, and a Docker runner for fast Linux container jobs (see
[Runners](#runners)).

## Access

| Detail | Value |
|---|---|
| URL | `https://scm.geekstyle.net` (public, via Cloudflare) — `gitlab.geekstyle.net` was retired 2026-09-27 |
| Pages | `pages.geekstyle.net` |
| Version | `gitlab/gitlab-ce:19.6.4-ce.0` (pinned; next required upgrade stop is 19.8; 19.6.4 = critical ExifTool fix, see the upgrade notes below) |
| IP | `192.168.4.201` (shared ingress-nginx) |
| Git over SSH | `git@git.geekstyle.net:<group>/<project>.git`, port 22 (IPv4: LAN/netbird; IPv6: LAN via `fd00:14::cafe:200`, internet via a port forward). See "Git over SSH" |
| Default admin | `root` |
| Initial root password | Stored in `/etc/gitlab/initial_root_password` inside the pod — **deleted after 24 hours**; reset via `gitlab-rake` if needed |

## Architecture

GitLab CE ships as an omnibus container — PostgreSQL, Redis, Puma, Sidekiq, Workhorse,
and nginx all run inside the single pod. This is intentional for homelab use: simpler
to operate than the full microservice Helm chart, which requires 8+ cores and 16+ GB RAM
dedicated to GitLab alone.

The runner is deployed separately via Helm and uses the Kubernetes executor, spawning
ephemeral pods in the `gitlab` namespace for each CI job.

## Resource Requirements

### Observed Usage (steady-state, ARM64)

| Component | CPU (actual) | Memory (actual) | CPU limit | Memory limit |
|---|---|---|---|---|
| GitLab CE pod | ~80m | ~3.7 Gi | 4000m | 10 Gi |
| GitLab Runner | ~18m | ~20 Mi | — | — |
| **Total** | **~100m** | **~3.7 Gi** | | |

GitLab is **pinned to k3-node1** with a `nodeSelector` in `gitlab.yaml`, because node4 is reserved for
Ollama/RKLLaMA. At first install it was unpinned and landed on k3-node4. The table below is from that
install and is kept as history.

### Impact on Cluster Headroom

Each node has 16 GB RAM. Node memory utilisation before and after GitLab, *at install time (GitLab then
on k3-node4; historical)*:

| Node | Before GitLab | After GitLab |
|---|---|---|
| k3-node1 | ~43% (6.9 Gi) | ~40% (6.4 Gi) |
| k3-node2 | ~40% (6.4 Gi) | ~43% (6.9 Gi) |
| k3-node3 | ~44% (7.1 Gi) | ~47% (7.5 Gi) |
| k3-node4 (GitLab) | ~39% (6.2 Gi) | **~52% (8.3 Gi)** |

At install time k3-node4 carried the GitLab pod at ~52%, with ~7.7 Gi still free. GitLab now runs on k3-node1.

### CPU Behaviour

GitLab is CPU-quiet at idle (~80m). Spikes occur during:
- **Git push/pull** — Gitaly and Puma spike to ~500m–1000m briefly
- **CI job dispatch** — runner spawns a pod; the job pod itself consumes CPU separately
- **Sidekiq background jobs** — background email, webhooks, cleanup; typically <200m

The 4000m CPU limit gives GitLab full use of 4 cores if needed without starving other
workloads, since no other single pod on the cluster requests more than ~1000m.

### First-Boot Resource Spike

During the initial `gitlab-ctl reconfigure` run (first pod start only), all internal
services (PostgreSQL, Redis, Puma workers, Sidekiq) start simultaneously. Memory
peaks at ~8–9 Gi during this window. A 7 Gi limit caused OOM kills during testing —
the 10 Gi limit exists specifically to survive this startup burst. After reconfigure
completes, steady-state drops to ~3.7 Gi.

### Runner Job Pods

Each CI job spawned by the Kubernetes executor creates an ephemeral pod in the `gitlab`
namespace. These pods exist only for the duration of the job and are cleaned up
automatically. Resource usage depends entirely on the job's workload — the
`alpine/git`-based mirror-sync job uses ~50m CPU and ~100 Mi RAM.

## Storage

| Volume | StorageClass | Size | Mount |
|---|---|---|---|
| `gitlab-data` | Longhorn | 50 Gi | `/etc/gitlab`, `/var/log/gitlab`, `/var/opt/gitlab` (via subPath) |

A single PVC with three subPaths keeps config, logs, and data together while making
it possible to back up or snapshot the whole installation as one Longhorn volume.

## Installation

```bash
kubectl apply -f gitlab.yaml
```

First boot takes **15–20 minutes** on ARM64. The omnibus reconfigure run (database
migrations, asset compilation, service startup) completes before the readiness probe
passes. Do not set a liveness probe — it will kill the pod before init finishes.

Watch progress:

```bash
kubectl logs -n gitlab -l app=gitlab -f
# Or check internal service status once the container is running:
kubectl exec -n gitlab $(kubectl get pod -n gitlab -l app=gitlab -o jsonpath='{.items[0].metadata.name}') -- gitlab-ctl status
```

## GitLab Runner Installation

The runner requires a runner authentication token generated after GitLab is up:

```bash
# 1. Create a runner via the API (get a personal access token first)
PAT=$(kubectl exec -n gitlab $(kubectl get pod -n gitlab -l app=gitlab -o jsonpath='{.items[0].metadata.name}') -- \
  gitlab-rails runner "
token = User.find_by_username('root').personal_access_tokens.create(
  name: 'runner-setup', scopes: ['api'], expires_at: 1.day.from_now
)
puts token.token
")

RUNNER_TOKEN=$(curl -s -X POST "http://gitlab.gitlab.svc.cluster.local/api/v4/user/runners" \
  -H "PRIVATE-TOKEN: $PAT" \
  --form "runner_type=instance_type" \
  --form "description=k3s-cluster-runner" | python3 -c "import sys,json; print(json.load(sys.stdin)['token'])")

# 2. Install via Helm
helm repo add gitlab https://charts.gitlab.io
helm install gitlab-runner gitlab/gitlab-runner \
  --namespace gitlab \
  --set gitlabUrl=http://gitlab.gitlab.svc.cluster.local \
  --set runnerToken=$RUNNER_TOKEN \
  -f gitlab-runner-values.yaml
```

> **Note:** Use `http://gitlab.gitlab.svc.cluster.local` as the GitLab URL — not the
> external hostname. The runner pod resolves internal cluster DNS, not your local
> `/etc/hosts` entry.

## Pull Mirroring (CE workaround)

GitLab CE does not include pull mirroring (EE only). Use a scheduled CI/CD pipeline instead:

1. Create a project in GitLab
2. Add CI/CD variables (Settings → CI/CD → Variables):
   - `UPSTREAM_URL` — source repo URL (embed credentials if private)
   - `GITLAB_TOKEN` — project access token with `write_repository` scope
3. Add `.gitlab-ci.yml` to the project:

```yaml
mirror-sync:
  image: alpine/git
  script:
    - git clone --mirror "$UPSTREAM_URL" repo.git
    - cd repo.git
    - git push --mirror "https://oauth2:${GITLAB_TOKEN}@scm.geekstyle.net/${CI_PROJECT_PATH}.git"
  only:
    - schedules
```

4. Create a schedule under CI/CD → Schedules (e.g. `0 * * * *` for hourly)

## TLS / public access

TLS terminates at Cloudflare; GitLab itself serves plain HTTP behind the ingress
(`listen_https=false`, `external_url 'https://scm.geekstyle.net'`) and takes the client IP
from `CF-Connecting-IP` (trusted `10.42.0.0/16`). Sign-up is off and admins must use 2FA.
Git over SSH goes to `git.geekstyle.net`, not through Cloudflare (see "Git over SSH"). Cloudflare's free plan caps request bodies at
100 MB, which limits large pushes over HTTPS.

## Runners

| Runner | Executor | Where | Tags | Untagged jobs |
|---|---|---|---|---|
| `k3s-cluster-runner` | Kubernetes (ARM64 job pods) | Helm release `gitlab-runner` in namespace `gitlab` | none | **yes** |
| `mac-studio-ci` | shell (no containers) | Mac Studio, `/Users/gitlab-ci/gitlab-runner/`, LaunchDaemon `com.mdella.gitlab-runner-ci`, runs as the non-admin user `gitlab-ci`; **project/group runner for cheshire** | `macos`, `arm64`, `shell`, `metal`, `mac-studio` (`arm64` replaced a wrong `amd64` 2026-10-30) | **no** |
| `mac-studio-docker` | Docker (Linux arm64 containers) | Mac Studio, `~/gitlab-runner/` (mdella), LaunchDaemon `com.mdella.gitlab-runner`; containers run in mdella's Colima VM | `docker`, `mac-studio-docker` | **no** |

Keep each runner's minor version equal to GitLab's (never newer) and upgrade runners with GitLab. GitLab 19.6.4; cluster runners 19.6.3 (chart 0.95.3, 2026-12-26); Mac Studio runners 19.6.3 (2026-12-26, `mac-runner-upgrade.sh v19.6.3`). Runner versions are released separately from GitLab: 19.6.3 (2026-12-16) is the newest 19.6 runner.

**Mac Studio runners.** Two `gitlab-runner` processes, one per Unix user:

- **`mac-studio-ci` (shell) runs as `gitlab-ci`**, a hidden standard user (uid/gid 450, password `*`, no
  login) that is in neither `admin` nor `staff`. `mdella` is an admin, so the original shell runner
  (`mac-studio-mdella`, retired 2026-10-09) ran CI jobs with admin rights. Keeping `gitlab-ci` out of
  `staff` matters too: the shared model stores `/Users/Shared/{comfyui,ollama}/models` are
  group-`staff` writable, so jobs can read the weights but not change or delete them. It can't
  enter `mdella`'s home. Config `/Users/gitlab-ci/gitlab-runner/config.toml`: `concurrent = 1`,
  `limit = 1`, `request_concurrency = 2` — one job at a time, so two GPU jobs never overlap.
  `uv` is copied into `/Users/gitlab-ci/.local/bin`; anything else a job needs must be installed
  for that user.
- **`mac-studio-docker` runs as `mdella`** in `~/gitlab-runner/config.toml` (`concurrent = 2`,
  `limit = 2`, `request_concurrency = 2`; with 1, GitLab's long-poll can tie up a runner's only
  request slot). It stays on `mdella` because Colima's Docker socket is `mdella`-only; its jobs are
  isolated in containers anyway.

Both processes reload their `config.toml` when it changes. Setup scripts in `~/gitlab-runner/`:
`register-docker.sh`, `install-service.sh`, and `ci-user/01-create-user.sh` (sudo),
`ci-user/02-install-runner.sh`, `ci-user/03-retire-mdella-shell-runner.sh`.

**GPU memory:** only `mac-studio-ci` can use the GPU (the Colima VM has none), and it runs one job
at a time. The remaining risk is outside CI: `llama-server` keeps ~53 GB resident and Ollama and
ComfyUI load models on demand, all from the same 96 GB. Jobs that load large models should check
free memory or free it first (`ai-mem big`).

The Docker runner sends jobs to mdella's **Colima** engine
(`unix:///Users/mdella/.colima/default/docker.sock` — an Ubuntu arm64 VM with 4 CPUs, 8 GB RAM
and a 60 GB disk, started at boot by `com.mdella.colima` and shared with the `ziti-host`
container). Default image `alpine:latest`, pull policy `if-not-present`, **not privileged**, so
Docker-in-Docker image builds don't work. Same architecture as the cluster runner, but on M3
Ultra cores. jax's Docker Desktop on the same Mac is a separate engine and is not used.

**Choosing a runner is done per job, with `tags:` in `.gitlab-ci.yml`.** A job runs only on
a runner that has *all* of the job's tags. Jobs without `tags:` go to the cluster runner,
because neither Mac runner accepts untagged jobs.

```yaml
lint:                     # no tags -> k3s cluster runner, in a container
  image: python:3.12-slim
  script:
    - python -m compileall .

mac-build:                # macOS shell runner
  tags: [macos]
  script:
    - uv run pytest

gpu-render:               # needs the Mac's Apple GPU
  tags: [macos, metal]
  script:
    - uv run python render.py

fast-test:                # Linux container on the Mac Studio's Docker runner
  tags: [docker]
  image: python:3.12-slim
  script:
    - pip install -r requirements.txt
    - pytest
```

To send every job in a file to the Mac, use `default:`:

```yaml
default:
  tags: [macos]
```

On the Docker runner, `image:` and `services:` work as usual. On the shell runner they are ignored — jobs run directly on the Mac
as `gitlab-ci`, with whatever is installed for that user (`uv` is on its `PATH`). It is registered
as a project/group runner for cheshire rather than for every project. Tags, "run untagged jobs" and locking are set in GitLab's UI when the
runner is created (Admin → CI/CD → Runners, or Project → Settings → CI/CD → Runners).

## Common Commands

```bash
# Pod and runner status
kubectl get pods -n gitlab

# GitLab logs
kubectl logs -n gitlab -l app=gitlab --tail=50

# Internal service health
kubectl exec -n gitlab $(kubectl get pod -n gitlab -l app=gitlab -o jsonpath='{.items[0].metadata.name}') -- gitlab-ctl status

# Reset root password
kubectl exec -n gitlab -it $(kubectl get pod -n gitlab -l app=gitlab -o jsonpath='{.items[0].metadata.name}') -- \
  gitlab-rake "gitlab:password:reset[root]"

# Get initial root password (valid for 24h after first boot)
kubectl exec -n gitlab $(kubectl get pod -n gitlab -l app=gitlab -o jsonpath='{.items[0].metadata.name}') -- \
  grep 'Password:' /etc/gitlab/initial_root_password

# Runner registration check
kubectl logs -n gitlab -l app=gitlab-runner --tail=20
```

## ARM64 Tuning Notes

The default omnibus puma and sidekiq worker counts are sized for x86 servers with
dedicated RAM. On ARM with shared cluster resources, the following reductions in
`GITLAB_OMNIBUS_CONFIG` prevent OOM during startup:

```
puma['worker_processes'] = 2
sidekiq['concurrency'] = 5
prometheus_monitoring['enable'] = false
```

Disabling the internal Prometheus prevents port conflicts with the cluster's
kube-prometheus-stack.

Memory limit is set to 10 Gi. The container OOM-kills at lower values during the
first-boot reconfigure run when all internal services start simultaneously.

## Files

| File | Purpose |
|---|---|
| `gitlab.yaml` | Namespace, PVC, Deployment, Service, and Ingress |
| `gitlab-runner-values.yaml` | Helm values for the GitLab Runner (token supplied at install time) |
| `tests/test-gitlab.yaml` | Job to verify readiness, liveness, and API endpoints |

- **MCP server** enabled 2026-10-08 (`mcp_server_enabled`, off by default in CE) for Hermes — see `../hermes/README.md`.

## SSO users (2026-10-08)

- GitLab's OIDC client is now the Zitadel app **"GitLab (scm)"** in project **`scm`** (Secret `gitlab-oidc`, same key
  names; previous homelab-project secret backed up off-repo). Anyone signing in needs the `scm` grant.
- **Adding a person** without waiting for admin approval (`omniauth_block_auto_created_users`): create the user in
  `gitlab-rails runner` with a random password, `skip_confirmation`, and an identity
  `provider: "openid_connect", extern_uid: "<their Zitadel user id>"` — their first "Sign in with geekstyle" lands in
  that account. Done for the second user (2026-10-08).
- **`luna-bot`**: plain user for the Luna assistant's GitLab MCP access (PAT scope `mcp`); grant it project/group
  membership deliberately. See `agents/luna/README.md` (private repo `hermes-config`).

## Rate limits (2026-10-08)

Sized for a home Starlink uplink (the scarce resource is upload bandwidth). GitLab sees real client IPs through the
tunnel (`real_ip` trusts the pod CIDR), so limits are per visitor, not per cloudflared pod. Set via
`gitlab-rails runner` (`ApplicationSetting`), equivalently Admin → Settings → Network → User and IP rate limits:

| Limit | Value |
|---|---|
| Unauthenticated web | 600 req / 600 s |
| Unauthenticated API | 300 req / 600 s |
| Unauthenticated Git over HTTP | **600 req / 600 s** (raised from 60 on 2026-10-09: git's first `info/refs` per fetch is unauthenticated, so CI bursts from the Mac runner's single public IP hit 429 "Retry later") |
| Unauthenticated search | 10 / min |
| Authenticated web, authenticated API | 7200 req / 3600 s each |

Cloudflare edge layer (applied 2026-10-08 via API): rate-limiting rule (zone `http_ratelimit` entrypoint) on host
`scm.geekstyle.net` + `pages.geekstyle.net`, block 10 s when exceeded. Started at 100 req / 10 s per IP (burst test: 130
parallel requests → 429s, recovered within seconds); **relaxed 2026-10-09 to 400 req / 10 s with `/assets/*` and
`/uploads/*` not counted** — the owner hit error 1015 browsing MRs/pipelines (one GitLab page = dozens of JS chunks,
icons and API polls, and every device at home shares one public IP). And **AI crawler blocking** (`bot_management.ai_bots_protection: block`). **Bot Fight Mode is deliberately
off**: on the free plan it can challenge non-browser clients and cannot be bypassed by rules — that would break
`git clone` from outside and the Hermes / Luna GitLab MCP connections, which reach scm through Cloudflare.
The API token needs Zone → WAF: Edit and Zone → Bot Management: Edit for these.

## GitLab Pages (2026-10-08)

`https://pages.geekstyle.net/<namespace>/<project>/` — **namespace in path** (`gitlab_pages['namespace_in_path']`),
because `<ns>.pages.geekstyle.net` is a 2-level wildcard that Cloudflare's free Universal SSL doesn't cover. Pages nginx
listens on :80 in the same pod (`pages_nginx['listen_https'] = false`, real IP from CF-Connecting-IP); the gitlab Ingress
has a second host `pages.geekstyle.net`; tunnel rule + proxied CNAME; the Cloudflare rate-limit rule covers it too.
A project publishes with a CI job named `pages` that leaves its site in `public/` (runner = the arm64 k8s runner).
First user: `luna/docs` (see `agents/luna/README.md` (private repo `hermes-config`)).

## Group layout (2026-10-08)

```
geekstyle/               public   umbrella (owner)
├── platform/            private  what runs the homelab (runner-smoke-test moved here; planned: turing-pi-k3 mirror,
│                                 hermes-config, network/OPNsense backups)
├── oss/                 public   forks of upstream we patch (planned: hermes-agent fork instead of a .patch file)
├── projects/            public   things meant to be shared
└── members/             public parent, personal subgroups PRIVATE
    ├── cheshire/        private  owner (Cheshire's workspace)
    └── <user>/          private  each person + their agent's bot (e.g. Luna's)
luna/docs                public   Luna's Pages site — kept top-level for the short URL pages.geekstyle.net/luna/docs/
```
The old top-level `homelab` group (empty) was deleted; `geekstyle-deletion_scheduled-6` is already pending deletion.
Assistant identities: Mickey none; Cheshire = `cheshire-bot` (Maintainer members/cheshire, Developer platform + projects); Luna =
`luna-bot` (member of its person's `members/<user>` group only, plus the luna/docs project token held by `luna-publish`).

`geekstyle` group defaults (2026-10-08): default-branch protection = only Maintainers push/merge, no force-push,
developers can't do the initial push; project creation = Maintainers+; subgroup creation = Owners; access requests
("join") off on the group, all subgroups and projects; sharing with groups outside the hierarchy blocked. Instance
defaults for new projects/groups were already **private** (public is always a deliberate choice).

## Upgrade 19.3.3 → 19.4.1 (2026-10-09)

No required stop (next: 19.5). Steps: `gitlab-backup create BACKUP=pre-19.4-20261009` (copied to node1
`~/gitlab-backups/` with `gitlab-secrets-20261009.json`; plain `kubectl exec cat` truncated the stream — copy in 1 MB base64
chunks with a per-chunk sha256 check), pre-pull `gitlab/gitlab-ce:19.4.1-ce.0` on node1, bump the pinned tag, apply
(Recreate: ~4 min to Ready). Checks: all services up incl. gitlab-pages, no pending migrations (6 batched background
migrations finishing — let them complete before the 19.5 stop), both Pages sites 200, MCP server 28 → 43 tools.
Runner chart 0.92.2 → **0.93.0 (runner 19.4.0)**: `helm upgrade gitlab-runner gitlab/gitlab-runner -n gitlab --version
0.93.0 --reuse-values -f gitlab-runner-values.yaml`; smoke pipeline on `geekstyle/platform/runner-smoke-test` passed.
Mac Studio runners 19.3.3 → **19.4.1** (official darwin-arm64 binary, sha256-checked against `release.sha256`): swapped
`~/gitlab-runner/bin/gitlab-runner` (old kept as `gitlab-runner.19.3.3`), then `kill -QUIT` the idle process — a graceful
stop — and the LaunchDaemon's KeepAlive restarted it on the new binary; `gitlab-runner verify` passed for both runners.

19.4 notes that matter here: MCP tool governance (Free) — write tools default "Always Ask", but verified it does **not**
block external MCP clients (cheshire-bot created and then deleted a test issue via `save_work_item`). New MCP tools include
`add_commit` (native commits), `save_note` (replaces create_*_note), `save_work_item` (needs `type_name: "Issue"`).
Hermes' GitLab MCP connections parked during the downtime and revived on their own.

## Container registry (2026-10-11)

**https://registry.geekstyle.net** — GitLab's built-in registry, **LAN + netbird only** (same pattern as
`s3.geekstyle.net`): registry nginx inside the GitLab pod on :80 by server_name, Ingress `gitlab-registry` with a
Let's Encrypt cert via DNS-01 (`letsencrypt-dns01`), no body limit. Not on the Cloudflare tunnel (100 MB request cap
would break layer pushes; images stay off the internet). Token auth realm `https://scm.geekstyle.net/jwt/auth`.
Blobs on the `gitlab-data` PVC.

- DNS: public **DNS-only** A record `registry.geekstyle.net → 192.168.4.201` (for netbird clients) **plus an OPNsense
  Unbound host override to the same IP** — Unbound's rebinding protection drops public answers that point at private
  IPs, so without the override LAN/cluster lookups return nothing.
- Every project has `registry.geekstyle.net/<group>/<project>`. Push with a token that has `write_registry` (or `api`);
  clusters pull with a project **deploy token** (`read_registry`) as an imagePullSecret.
- The Mac CI runners can't reach it (no LAN route); build images on node1 or an in-cluster runner.
- First user: `geekstyle/platform/coder-workspace` (see `../coder/README.md`).

## Upgrade 19.4.1 → 19.4.2 (2026-10-14, security)

19.4.2 (released 2026-10-12) fixes **CVE-2026-97229** (CVSS 10.0: unauthenticated code execution through a crafted
regex in CI/CD config) plus CVE-2026-16301 (8.5) and CVE-2026-14814 (8.2). Patch release, no manual steps: Longhorn
snapshot `gitlab-data-pre-19-4-2` of `gitlab-data`, waited for zero running/pending jobs, bumped the pinned tag, applied
(Recreate). ~7.5 min until Ready; 0 pending migrations, all omnibus services up. The k3s runner panics while GitLab
answers 502 and restarts by itself (4 restarts, then online). Runners need no change (server-side flaw; the runner chart
0.93.0 / 19.4.0 is the latest).

## Upgrade 19.4.2 → 19.4.3 (2026-10-22, security)

19.4.3 (released 2026-10-21, with 19.5.1) fixes **CVE-2026-110264** (critical: unauthenticated code execution through
an integer overflow when compiling a crafted regular expression; all versions from 7.0) plus 2 High (OmniAuth→LDAP
auto-linking, which doesn't apply here since login is Zitadel OIDC; cache poisoning in OAuth/OIDC discovery endpoints), 6
Medium and 4 Low. Same procedure as 19.4.2: Longhorn snapshot `gitlab-data-pre-19-4-3`, 0 running/pending jobs,
**pre-pulled the image on node1** with a throwaway pod (`nodeName: k3-node1`, `command: ["true"]`), bumped the pinned
tag, applied (Recreate). **~4 min to Ready** (vs ~7.5 min without the pre-pull). Checks: `/api/v4/version` → 19.4.3
(rev 6a00caa6455, KAS 19.4.3), all 12 omnibus services up, 0 pending migrations, sign-in page and Pages 200. The API
answered 502 for ~1 min after Ready; the k3s runner restarted 5 times meanwhile and then came back by itself (known). 19.5.1
deferred to a planned upgrade (main draw: the generally available built-in MCP server).

**Runners after 19.4.3 (2026-10-22):** the k3s runner went from 19.4.0 to **19.4.1**: chart 0.93.0 still, with the image pinned in
`gitlab-runner-values.yaml` (`alpine-v19.4.1`, whose one fix is for the Kubernetes executor). `helm upgrade gitlab-runner
gitlab/gitlab-runner -n gitlab --version 0.93.0 --reuse-values -f gitlab-runner-values.yaml`; `gitlab-runner verify` →
valid. The Mac Studio runners were already on 19.4.1. Runner 19.5.0 / chart 0.94.0 waits for GitLab 19.5.

## Git over SSH (2026-10-24)

**`git@git.geekstyle.net:<group>/<project>.git`**, port 22: GitLab's own sshd (gitlab-shell, keys only) on a dedicated
MetalLB Service `gitlab-ssh` ([`ssh.yaml`](ssh.yaml)). It doesn't go through Cloudflare, so there's no 100 MB request cap.

| | Address | Reachable from |
|---|---|---|
| IPv4 | `192.168.4.211` | LAN, netbird (route 192.168.4.0/22) |
| IPv6 | `fd00:14::cafe:200` (VLAN 14 ULA, since 2026-11-09) | LAN, and the internet via `<VLAN 14 /64>::cafe:200` (OPNsense port forward) |

- Before this, the internal Service exposed sshd only as ClusterIP :2222, so SSH clone URLs (`scm.geekstyle.net:2222`)
  worked from nowhere outside the cluster. Now `gitlab_ssh_host = git.geekstyle.net`, `gitlab_shell_ssh_port = 22`
  (gitlab.yaml); the ClusterIP :2222 port still exists for in-cluster use.
- **MetalLB:** a dual-stack Service gets both IPs from **one** pool, so pool `git-ssh` holds `192.168.4.211/32` and the
  IPv6 /128 (autoAssign off), with its own L2Advertisement. `default-pool` was split around .211
  (192.168.4.200–210, 212–220, fd00:14::200–220; fd00::200–220 before 2026-11-08). `externalTrafficPolicy: Local` keeps client IPs in GitLab's logs.
- **DNS:** Cloudflare DNS-only `A 192.168.4.211` and `AAAA <prefix>::cafe:200` (TTL 300). OPNsense Unbound **host overrides
  for both A and AAAA**: rebinding protection strips the private A, and an A-only override hides the public AAAA
  (Unbound then answers the name locally).
- **Host key** (ED25519): `SHA256:EGdGWap6ZZCc0aDy+M6YRkgDdjDEjC47oqI9PInwWYU`. It is kept in /etc/gitlab on the
  `gitlab-data` volume, so it survives restarts.
- **Tested:** the router resolves both addresses to node1's MAC (ARP/NDP), `ssh -4`/`ssh -6 git@git.geekstyle.net`
  reach gitlab-shell (publickey stage), and project `ssh_url_to_repo` shows the new URL.
- **Since 2026-11-09 (prefix-independent inside):** the Service's IPv6 is the ULA `fd00:14::cafe:200` (pool `git-ssh`), and
  Unbound's AAAA override points at it. From the internet, OPNsense port-forwards IPv6 TCP 22 for alias `git_ssh_v6`
  (Dynamic IPv6 Host, now bound to **BLUE_V14**, host ID `::cafe:200`, follows the prefix) to `fd00:14::cafe:200`; WAN
  rule 210 now passes destination `git_ssh_ula` (pf filters after the translation). Tested from the Ziti controller:
  the public address returns GitLab's SSH banner. Backup before: node1 `~/opnsense-backups/config-before-git-ssh-nat-20261109.xml`.
  Cloudflare AAAA updated the same day; from outside, `ssh -6 git@<resolved address>` reaches gitlab-shell (publickey) and the
  ED25519 host key matches.
- **If the Starlink prefix changes:** only the public Cloudflare AAAA record has to change (to `<new VLAN 14 /64>::cafe:200`,
  what `git_ssh_v6` resolves to). Nothing in the cluster, Unbound or the firewall rules does. **Automated (pending, 2026-11-09):**
  CronJob `ddns/git-aaaa-ddns` (k3s-gitops `manifests/git-aaaa-ddns`, k3s-gitops!6) checks every 5 minutes. It reads the
  public IPv6 address pods leave from (Cloudflare `/cdn-cgi/trace`; pods are masqueraded to the node's VLAN 14 address),
  takes its /64 + `::cafe:200`, and patches the existing DNS-only AAAA when it differs. It never creates or deletes
  records. Token: Cloudflare "Edit zone DNS" for geekstyle.net only, stored by the owner with `~/put-cf-ddns-token.sh`
  (node1) at OpenBao `secret/k8s/ddns/cloudflare` (with the zone ID), synced by ESO. Live once the token is stored and
  the app synced.
- **Internet (IPv6 only; IPv4 is CGNAT), opened 2026-10-24** (original design, replaced 2026-11-09 above): OPNsense alias `git_ssh_v6` (Dynamic IPv6 Host, LAN,
  host ID `::cafe:200`; follows prefix changes) + WAN rule seq 210: pass IPv6 TCP 22 from any → `git_ssh_v6`. Same pattern
  as the node SSH rule (seq 200 → `k3s_cluster`). Config backup before the change: node1
  `~/opnsense-backups/config-before-git-ssh-v6-20261024.xml` (not in git, contains secrets). Tested from an outside host (the
  Ziti controller): `ssh -6 git@git.geekstyle.net` reaches gitlab-shell, host key matches, and IPv4 from outside times out as
  intended. gitlab-shell accepts keys only; CrowdSec's IPv6 blocklist rules apply first.

## Upgrade 19.4.3 → 19.4.5 + runners 19.4.3 (2026-10-30, security)

**CVE-2026-111943** (patch release 19.5.3 / 19.4.5, 2026-10-29): eight eMudhra intermediate CA certificates had their private
keys compromised; GitLab stops trusting them in the certificate stores it ships. Affects every 19.4 version before 19.4.5.
GitLab says **runners must be upgraded too**, because they verify certificates themselves. It names runner 19.5.1, whose
fix is "base images 0.0.58"; runner **19.4.2/19.4.3 backport exactly that** (19.4.3 is on 0.0.59), so 19.4.3 keeps the
runner ≤ GitLab rule. Job images that carry their own `ca-certificates` need rebuilding to pick it up as well.
- GitLab: Longhorn snapshot `gitlab-data-pre-19-4-5`, 0 jobs running, image pre-pulled on node1, tag bumped. About 5 minutes
  to the API answering; version 19.4.5 (rev 2c6f5521891, KAS 19.4.5), 12 services up, 0 pending migrations, sign-in and Pages
  200, `git.geekstyle.net` SSH answers.
- k3s runner: `alpine-v19.4.3` in `gitlab-runner-values.yaml` (chart 0.93.0), `gitlab-runner verify` valid.
- Mac Studio runners: [`mac-runner-upgrade.sh`](mac-runner-upgrade.sh), run on the Mac as mdella (`bash mac-runner-upgrade.sh
  v19.4.3`): official darwin-arm64 binary checked against `release.sha256`, old binary kept as `gitlab-runner.<old>`,
  graceful SIGQUIT, and the LaunchDaemons restart both runners. The cluster has no SSH access to the Mac, by design.
  Run 2026-10-30 by the owner: the Docker runner restarted on its own, but the **shell runner's LaunchDaemon did not**
  (a SIGQUIT exit counts as a clean exit), so it stayed stopped until `sudo launchctl kickstart -k
  system/com.mdella.gitlab-runner-ci`. The script now does that itself. Verified: GitLab lists all three runners on 19.4.3, and
  nginx shows both Mac runners polling `/api/v4/jobs/request` every 1–2 s. The API's `contacted_at` lags because GitLab
  caches heartbeats, so check the access log rather than that field.

## Upgrade 19.4.5 → 19.5.3 (2026-11-04)

19.5 is a **required upgrade stop** (19.x stops: 19.2, 19.5, 19.8, 19.11), so landing on it is fine; the next upgrade may go
up to 19.8. Before: 0 unfinished batched background migrations, 0 running/pending jobs, nightly backup complete (9 h old),
Longhorn snapshot `gitlab-data-pre-19-5-3`, image pre-pulled on node1 with a throwaway `nodeName` pod. Bumped the tag,
applied (Recreate). About 10 minutes to Ready. Checks: Rails VERSION 19.5.3, 12 omnibus services up, 0 pending migrations,
sign-in and Pages 200, 3 runners online. 19.5 queues new batched background migrations
(`MarkDoneFinalizedMergeRequestTodos` was running right after the upgrade); let them finish
(Admin → Monitoring → Background migrations) before going past 19.5.

`/-/readiness` through the ingress answers **404** (it is limited to the monitoring IP whitelist), so it is no use as a
"GitLab is up" probe from node1; check `/users/sign_in` for 200 instead.

Runners stay on 19.4.3 for now (runner ≤ GitLab holds). Runner 19.5.2 / chart 0.94.2 is available for the next round.

## Mac runners 19.4.3 → 19.5.4 (2026-11-27)

The k3s runner went to 19.5.4 (chart 0.94.4) on 2026-11-26 with GitLab 19.5.8. The two Mac Studio runners followed a day
later: `bash mac-runner-upgrade.sh v19.5.4` (from `cd /`). Both came back on their own this time, no kickstart needed;
`gitlab-runner verify` → both valid. Old binaries kept as `gitlab-runner.19.4.3`. Runner 19.6 / chart 0.95.x waits for
GitLab 19.6.

## LFS over pure SSH (2026-11-03)

`gitlab_shell['lfs_pure_ssh_protocol'] = true` lets git-lfs 3.5.1+ move LFS files over SSH (`git.geekstyle.net`, LAN/netbird).

gitlab-shell ends the client's SSH session in the pod, then sends the file on over HTTP to `external_url` (`https://scm.geekstyle.net`). There is no setting for a separate address. Out of the box the pod resolves `scm` to Cloudflare, so the 100 MB cap still applied: a 150 MiB upload failed with `internal error (413)`.

Fix in place: the `gitlab` Ingress has a `letsencrypt-dns01` certificate for `scm.geekstyle.net` (with `ssl-redirect: "false"`, because the tunnel connects over plain HTTP), and the Deployment's `hostAliases` maps `scm.geekstyle.net` to ingress-nginx (`192.168.4.201`). gitlab-shell is written in Go and reads `/etc/hosts`, so its requests stay in the cluster. GitLab's bundled `curl` still reaches Cloudflare over IPv6, which doesn't matter here.

Second fix in place: `nginx['gzip_enabled'] = false`. With gzip on, the pod's Omnibus nginx gzipped LFS object responses (served as `text/html`) and sent them chunked with no Content-Length. Go's HTTP client unpacks gzip on its own and then reports the length as -1, which gitlab-shell rejected (`expected valid size, got "-1"`). Public traffic is still compressed by Cloudflare. LAN/netbird browsers now get uncompressed pages.

Results with git-lfs 3.8.1, GitLab 19.4.5, gitlab-shell 14.57.3:

| Test | Original setup | With both fixes |
|---|---|---|
| Upload 150 MiB over SSH | 413 from Cloudflare | Works, 9 s. Workhorse's `body_limit` 104857600 is not enforced on this route |
| Download 150 MiB over SSH | Not reachable (upload failed) | Works, 7 s, checksum matches |
| Download 50 MiB over SSH | `expected valid size, got "-1"` | Works, 3 s, checksum matches |
| Download 1 MiB over SSH | Works | Not re-run |

Full round trip (2026-11-03): pushed a branch with a 150 MiB LFS file over SSH (11 s), then a fresh `git clone` over SSH fetched it (6 s) with a matching checksum. Both used git-lfs's `ssh` transfer adapter, and Workhorse logged the PUT and GET coming from the ingress-nginx pod, not Cloudflare.

HTTPS LFS (older git-lfs, or `lfs.sshtransfer=never`) still goes through Cloudflare, with its 100 MB cap.

## Upgrade 19.5.3 → 19.5.8 (2026-11-20, security)

Picks up three security releases: 19.5.4 (critical, git heap overflow CVE-2026-105437), 19.5.6 (37 fixes, including
two high-severity XSS) and 19.5.8 (critical, Ruby heap overflow CVE-2026-132825, Ruby 3.3.14; no new migrations).
19.5.7 was internal-only (GitLab Dedicated). Routine as for 19.4.2: checked 0 unfinished batched migrations, 0 pending
migrations and 0 running/pending CI jobs; Longhorn snapshot `gitlab-data-pre-19-5-8`; pre-pulled the image on node1;
`kubectl diff` showed only the tag; applied (Recreate). Ready after ~4 min, web 502 for another ~15 s. Checks: 12/12
omnibus services up, sign-in and Pages 200, registry 401 (expected), runner restarted itself as usual and came back.
The release notes mention a Postgres bump to 17.12, but the bundled server still reports 17.11.

Not fixed by this: GitLab's bundled nginx is still 1.31.4, affected by the nginx HTTP/2 RCEs (CVE-2026-123007 /
CVE-2026-123633, fixed in nginx 1.30.7 / 1.31.9). It is only reached from ingress-nginx over HTTP/1.1, so it is not
exposed; take the next GitLab patch that bumps nginx.

## Upgrade 19.5.8 → 19.5.9 (2026-12-08, security)

19.5.9 (patch release of 2026-11-25): 13 security fixes (12 medium, 1 low; among them a dependency-proxy session cookie
leak, unauthenticated Service Desk quick actions, approval reset bypass, SSRF in repository import), the GPGME double
free CVE-2026-129975, **nginx 1.31.9** (closes the HTTP/2 RCE note above) and PostgreSQL 17.12. Behaviour changes:
the first push to an MR after the upgrade drops its approvals (approvals aren't required here); CI job-token Git
requests now count toward the user's rate limit.

Same routine as 19.5.8: 0 unfinished batched migrations, 0 running/pending CI jobs, nightly backup complete; Longhorn
snapshot `gitlab-data-pre-19-5-9`; image pre-pulled on node1; `kubectl diff` showed only the tag; applied (Recreate).
Ready after ~4 min, sign-in 200 a minute later. Checks: API version 19.5.9, 12/12 omnibus services up, 0 pending
migrations, embedded nginx 1.31.9 and PostgreSQL 17.12, Pages sites 200, registry 401 (expected); the k3s runner's
polls failed during the downtime and resumed on their own. The Mac runners' `contacted_at` stayed at its
pre-upgrade value: their polls are held by Workhorse's long polling and answered 204 there, so Rails doesn't update it.
Check `/var/log/gitlab/gitlab-workhorse/current` for `jobs/request` by user agent instead (both Macs polling, 204).
Hermes' GitLab MCP sessions were parked during the downtime and revived on their own.

## Upgrade 19.5.9 → 19.6.4 (2026-12-15, security + minor)

19.6.4 (critical patch release of 2026-12-15) fixes **CVE-2026-151084**: bundled ExifTool 13.20–13.67 evaluates Perl
from crafted JSON in image metadata, which Workhorse runs on uploaded images (possible code execution). ExifTool goes to
13.68 and GitLab hardens the arguments it passes. Taking 19.6.4 also covers 19.5.10 / 19.6.3 (30 fixes, two high:
CVE-2026-109113 protected-branch secrets via MR pipelines, CVE-2026-137111 composite identity on protected refs).
Went straight to 19.6 instead of 19.5.11: one restart, and 19.5 → 19.6 needs no stop (stops are 19.2, 19.5, 19.8, 19.11).

Pre-checks from the 19.6 upgrade notes: bundled PostgreSQL 17 (17.12); all 61 batched background migrations finished
or finalized (incl. the 19.5 Duo checkpoint backfill); no custom nginx config, no zero-size buffers or `proxy_ssl_verify`.
19.6 turns on new default rate limits (blame 400/min, notes create 300/min, members delete 60/min; pipeline variables
over 10 MiB now fail) — watch for 429s, set a limit to 0 in admin settings if one bites.

Longhorn snapshot `gitlab-pre-19-6-4`; `kubectl diff` clean before the tag change; applied (Recreate). Ready in ~6 min.
Checks: Rails VERSION 19.6.4, ExifTool 13.68, 12/12 omnibus services up, 0 pending schema migrations (6 new 19.6
batched migrations running in the background), internal readiness all ok, sign-in 200, registry 401 (expected), Pages
`luna/docs` and `baltar/docs` 200, no Rails errors after boot, k3s and Mac runners polling (204). nginx stays 1.31.9.
Runners are now one minor behind (19.5.4), which is allowed; upgrade them in the next round.

## Second runner for agent-written jobs (2026-12-22)

Jobs on the cluster runner have no network limits, so scripts that an agent writes and nobody watches run on their own runner:
namespace `glitchy-jobs`, Helm release `glitchy-runner`, same chart and image as the cluster runner, a project runner locked to
one project. Job pods may reach DNS, GitLab and the IPv4 internet, not the LAN or the cluster. **Upgrade both releases together.**
Values and details: `agents/glitchy/jobs/` in the private repo `geekstyle/platform/hermes-config`.

## Runners → 19.6.3 (2026-12-26)

All four runners moved to 19.6.3, the newest 19.6 patch release (GitLab is 19.6.4; runner 19.7.0 / chart 0.96.0 waits for GitLab 19.7).

- **Mac Studio** (`mac-studio-docker`, `mac-studio-ci`): 19.5.4 → 19.6.3 with `bash mac-runner-upgrade.sh v19.6.3`; sha256 ok, both restarted by their LaunchDaemons, `gitlab-runner verify` valid. Old binaries kept as `gitlab-runner.19.5.4`.
- **Cluster** (`gitlab-runner` in `gitlab`, `glitchy-runner` in `glitchy-jobs`): chart 0.95.2 → 0.95.3, image `alpine-v19.6.3` pinned by digest in `gitlab-runner-values.yaml`. `helm upgrade … --version 0.95.3 --reset-then-reuse-values -f gitlab-runner-values.yaml` for the cluster runner; the same for `glitchy-runner` with `--set-string image.tag=<same tag@digest>`. Both rolled out, `verify` valid. The `glitchy-runner` values file in `hermes-config` (`agents/glitchy/jobs/`) still names 19.6.2 and needs the same tag.
- GitLab shows all four online on 19.6.3. The Mac mini runner (`mdella-mac-mini-macos-arm64`) is on 19.5.6 and is upgraded on that machine.
