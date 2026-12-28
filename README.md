<div align="center">

# Turing Pi 2.5 — ARM64 Kubernetes Home Lab

### A fully documented HA K3s cluster built on four RK1 compute modules

4× RK1 (RK3588) • 16 GB RAM per node • 1 TB NVMe per node • Ubuntu 24.04

K3s • Embedded etcd • Dual-Stack IPv4/IPv6 • Longhorn • MetalLB • Portainer

</div>

---

## Additional Applications

Beyond the core cluster infrastructure, this repository also documents real workloads deployed on top of the cluster — each with its own installation guide, configuration files, and operational notes. These serve as reference implementations for running production-grade applications on ARM64 Kubernetes in a home lab environment.

| Application | Directory | Description |
|---|---|---|
| [Prometheus](prometheus/README.md) | `prometheus/` | kube-prometheus-stack — Prometheus Operator, Alertmanager, kube-state-metrics, node-exporter; TSDB on a local-path PV pinned to k3-node4 |
| [Grafana](grafana/README.md) | `grafana/` | Metrics dashboards via LoadBalancer; ConfigMap-provisioned dashboards for all cluster applications |
| [MariaDB Galera](mariadb/README.md) | `mariadb/` | 3-node synchronous Galera cluster via mariadb-operator; local-path hostPath storage; full test + load-test suite |
| [ProxySQL](proxysql/README.md) | `proxysql/` | Galera-aware MySQL proxy with read/write splitting, connection pooling, and Prometheus exporter |
| [SeaweedFS](seaweedfs/README.md) | `seaweedfs/` | HA distributed object storage with S3-compatible API, MariaDB filer backend, and full load-test results |
| [OpenBao](openbao/README.md) | `openbao/` | Open-source Vault fork; 3-node Raft HA cluster for secrets management and Kubernetes auth |
| [Ghost Blog](ghost/README.md) | `ghost/` | Ghost 5/6 CMS on MariaDB with Longhorn storage, daily S3 backups, security headers, and ingress config |
| [OpenClaw AI Assistant](openclaw-discord.md) | `openclaw-discord.md` | Claude-backed AI agent with Discord front end |
| [Uptime Kuma](uptime-kuma/README.md) | `uptime-kuma/` | Self-hosted uptime monitoring with HTTP/TCP/ping checks and alerting |
| [GitLab](gitlab/README.md) | `gitlab/` | GitLab CE single-pod omnibus with Kubernetes-executor runner; pull-mirror workaround via scheduled CI pipelines |
| [SeaweedFS CSI Driver](seaweedfs-csi/README.md) | `seaweedfs-csi/` | Kubernetes CSI driver for SeaweedFS; provides `seaweedfs-storage` StorageClass with ReadWriteMany support |
| [AI Services](ai-services/) | `ai-services/` | Coding LLM stack — Ollama + RKLLaMA (NPU) on k3-node4, LiteLLM proxy at `ai.geekstyle.net`, LibreTranslate at `translate.geekstyle.net`; benchmarked on Rockchip ARM64 |
| [Mac Studio](mac-studio/README.md) | `mac-studio/` | Local AI host (M3 Ultra, 96 GB) — Ollama + llama-server LLMs, ComfyUI image generation, and the local coding-model benchmark results |
| [Paperclip](paperclip/README.md) | `paperclip/` | AI-agent control plane (org chart, tickets, budgets, heartbeats); single pod on k3-node3, Claude subscription auth |
| [Turing Pi BMC and tpi](bmc/README.md) | `bmc/` | Board firmware and `tpi` CLI, both from a community fork: versions, install, certificate pin, upgrade steps |
| [Cloudflare Tunnel](cloudflare/README.md) | `cloudflare/` | Public exposure without NAT: tunnel `k3s-geekstyle` (cloudflared ×2), Cloudflare Access in front of admin apps |
| [Zitadel](zitadel/README.md) | `zitadel/` | Identity provider at `auth.geekstyle.net` (Google federated); SSO for GitLab, Grafana, Open WebUI, OpenBao, Coder |
| [External Secrets](external-secrets/) | `external-secrets/` | External Secrets Operator syncing `secret/k8s/*` from OpenBao (ClusterSecretStore `openbao`) |
| [Hermes](hermes/README.md) | `hermes/` | Hermes Agent gateway (Signal assistant + per-profile API), SSH tool sandboxes and render service, in namespace `hermes` |
| [Honcho](honcho/README.md) | `honcho/` | Agent memory server (Honcho v3.0.12) + Hombre UI |
| Luna / Cheshire / Baltar / Glitchy | `agents/` in the private repo `geekstyle/platform/hermes-config` | Open WebUI front ends for Hermes profiles at `luna.` / `cheshire.` / `baltar.` / `glitchy.geekstyle.net`. Their folders name the people who use them, so they live in the private repo (new one: [runbook](runbooks/new-agent.md)) |
| [Coder](coder/README.md) | `coder/` | Per-user Claude Code workspaces at `coder.geekstyle.net` (Zitadel login) |
| [NetBird](netbird/README.md) | `netbird/` | Remote access to the cluster LAN over self-hosted NetBird |
| [SolarEdge inverter](solaredge/README.md) | `solaredge/` | SE7600A-US on the home LAN read locally over Modbus TCP (SunSpec, port 502); no installer account or cloud site needed |
| [Garage](garage/README.md) | `garage/` | Single-node S3 (Garage v2.5.0) in Docker on the UGREEN NAS at `nas.geekstyle.net:3900`; bucket `gitlab-lfs` for GitLab LFS (switch-over planned) |
| [Runbooks](runbooks/) | `runbooks/` | Full-cluster power-down / power-up scripts |

---

## Overview

This repository documents the build-out of a production-grade, high-availability Kubernetes cluster on a [Turing Pi 2.5](https://turingpi.com/product/turing-pi-2-5/) board using four RK1 compute modules. The project covers everything from initial OS flashing through cluster deployment, storage, networking, observability, security hardening, and real-world benchmark results — with a growing library of automation scripts and expanded use cases.

The goal is a complete, reproducible reference for anyone running ARM64 Kubernetes on Turing Pi hardware, whether for home lab learning, edge computing, or low-power always-on services.

**Total cluster specs at a glance:**

| | |
|---|---|
| **Nodes** | 4× Turing RK1 (3 server + 1 worker) |
| **CPU** | RK3588: 4× Cortex-A76 + 4× Cortex-A55 per node |
| **RAM** | 64 GB total (16 GB LPDDR4x per node) |
| **Storage** | 4 TB NVMe total (1 TB PCIe 3.0 ×4 per node) |
| **Network** | 1 Gbps per node via Turing Pi 2.5 backplane |
| **Power** | ~30–50 W total cluster draw |
| **OS** | Ubuntu 24.04 Server (ARM64) |

---

## Repository Contents

### 📘 Guides

| Document | Description |
|---|---|
| [turing-pi-k3s-guide.md](turing-pi-k3s-guide.md) | Complete HA K3s cluster deployment — OS setup, networking, K3s, kube-vip, MetalLB, Longhorn, Rancher, monitoring, and maintenance |
| [turing-pi-benchmark-guide.md](turing-pi-benchmark-guide.md) | Step-by-step benchmarking guide — Longhorn storage (kbench/FIO), control plane performance, and CIS security compliance (kube-bench) |
| [benchmark-comparison.md](benchmark-comparison.md) | ARM64 vs. x86 benchmark comparison — storage, control plane, and security results with workload recommendations |
| [openclaw-discord.md](openclaw-discord.md) | Deploying OpenClaw AI assistant on K3s with a Discord front end, Anthropic Claude LLM backend, and optional web search |

### 🔧 Scripts *(coming soon)*

Automation scripts for cluster lifecycle management, benchmarking, backup, and deployment will be organized here as the project grows.

---

## Cluster Architecture

The cluster uses a three-server HA topology with embedded etcd, giving it quorum-based consensus and automatic leader failover without an external database.

```
┌──────────────────────────────────────────────────────┐
│                 Turing Pi 2.5 Board                  │
│                                                      │
│       ┌──────────┐  ┌──────────┐  ┌──────────┐       │
│       │ k3-node1 │  │ k3-node2 │  │ k3-node3 │       │
│       │  Server  │  │  Server  │  │  Server  │       │
│       │  + etcd  │  │  + etcd  │  │  + etcd  │       │
│       └────┬─────┘  └────┬─────┘  └────┬─────┘       │
│            └─────────────┴─────────────┘             │
│                          │                           │
│                  1 Gbps Backplane                    │
│                          │                           │
│                   ┌────────────┐                     │
│                   │  k3-node4  │                     │
│                   │   Worker   │                     │
│                   └────────────┘                     │
│                                                      │
└──────────────────────────────────────────────────────┘
             VIP: 192.168.4.100 (kube-vip)
```

**Software stack:**

| Component | Solution | Purpose |
|---|---|---|
| Kubernetes | K3s (embedded etcd) | Lightweight, ARM64-native HA distribution |
| CNI | Flannel dual-stack | IPv4 + IPv6 pod networking |
| VIP | kube-vip | Floating control plane IP for HA failover |
| Load Balancer | MetalLB (L2 mode) | Dual-stack external service IPs |
| Ingress | Nginx Ingress Controller | HTTP/S routing with dual-stack support |
| Storage | Longhorn | Distributed, replicated NVMe storage |
| Dashboard | Portainer | Cluster management UI (192.168.4.200), see `portainer/` |
| Monitoring | Prometheus + Grafana | Metrics, dashboards, and alerting |

---

## Benchmark Summary

Full methodology and raw results are in [turing-pi-benchmark-guide.md](turing-pi-benchmark-guide.md). The [benchmark-comparison.md](benchmark-comparison.md) places these results in context against typical x86 K3s deployments.

### Storage (Longhorn via kbench/FIO)

| Metric | Turing Pi (Longhorn) | Turing Pi (Local NVMe) | Typical x86 (Longhorn) |
|---|---|---|---|
| Random Read IOPS | ~8,000–12,000 | ~35,000–50,000 | ~15,000–40,000 |
| Random Write IOPS | ~4,000–6,000 | ~20,000–30,000 | ~8,000–20,000 |
| Sequential Read | ~110 MB/s | ~900 MB/s | ~200–500 MB/s |
| Sequential Write | ~51 MB/s | ~450 MB/s | ~150–400 MB/s |

> **Key finding:** The 1 Gbps backplane limits Longhorn replicated writes to ~51 MB/s. Local NVMe performance is excellent for ARM64. This is a network topology constraint, not an ARM64 limitation.

### Control Plane Performance

| Operation | Turing Pi (ARM64) | Typical x86 |
|---|---|---|
| Cold pod start (25 pods, image pull) | ~45–90s | ~30–60s |
| Cached scale-out (25 pods) | ~3.2s | ~2–4s |
| Scale-in (25→0 pods) | ~8–12s | ~5–10s |
| Pod delete | <1s | <1s |

> **Key finding:** Cached operations are operationally equivalent to x86 for small-to-medium clusters.

### CIS Security Compliance

K3s on Turing Pi achieves the same CIS Kubernetes Benchmark compliance profile as x86 K3s deployments. No ARM64-specific security gaps were identified.

---

## Why Turing Pi?

The Turing Pi 2.5 with RK1 modules offers a unique combination that no x86 platform matches at this price and power point:

- **~$1,000** for a complete 4-node HA cluster with 64 GB RAM and 4 TB NVMe
- **30–50 W** total cluster power draw vs. 300–800 W for equivalent x86
- **Desk-sized** mini-ITX form factor — no rack required
- **Full HA** with automatic etcd failover and control plane VIP
- **Dual-stack IPv4/IPv6** networking throughout
- **Production-grade** storage with Longhorn replication and snapshots

For workloads that don't require x86's peak throughput — home lab learning, edge computing, IoT gateways, always-on services, CI/CD runners, monitoring stacks — this cluster delivers exceptional value.

---

## Getting Started

If you are building this cluster from scratch, follow the guides in order:

1. **[turing-pi-k3s-guide.md](turing-pi-k3s-guide.md)** — Flash Ubuntu, configure networking, deploy the full K3s stack
2. **[turing-pi-benchmark-guide.md](turing-pi-benchmark-guide.md)** — Validate your deployment with storage, control plane, and security benchmarks
3. **[benchmark-comparison.md](benchmark-comparison.md)** — Interpret your results relative to x86 baselines
4. **[OpenClaw guide](openclaw-discord.md)** — Deploy an AI assistant as your first real workload

---

## Roadmap

This repository will grow to include:

- [ ] Automation scripts for cluster bootstrap and node provisioning
- [ ] Helm chart collection for recommended workloads
- [ ] Longhorn backup and snapshot automation
- [ ] GitOps workflows (Flux or ArgoCD)
- [x] NPU enablement on RK3588 for local AI inference (RKLLM / RKLLaMA — deployed, benchmarked)
- [ ] Additional use case guides (media server, home automation, CI/CD runners)
- [ ] Upgrade and maintenance runbooks

---

## Prometheus — Metrics Collection

**Directory:** [`prometheus/`](prometheus/README.md)

The cluster uses **kube-prometheus-stack** (chart v83.6.0, Prometheus Operator v0.90.1) deployed as a single Helm release in the `monitoring` namespace. It bundles Prometheus, Alertmanager, the Prometheus Operator, kube-state-metrics, and node-exporter (one DaemonSet pod per node).

Prometheus TSDB is on a **20 Gi local-path PV pinned to k3-node4** (`prometheus-tsdb-localpath`). Prometheus is exposed via MetalLB at **`http://192.168.4.210:9090`** (LAN only, no authentication) and is also reachable through Grafana.

**ServiceMonitor pattern:** Each application in this repo defines its own `ServiceMonitor` with the `release: monitoring` label. The Operator picks these up automatically across all namespaces. No changes to the Prometheus configuration are needed when adding new applications.

**Key installation notes:**
- CRDs must be applied manually with `--server-side` before every install/upgrade — the chart's built-in CRD upgrade Job fails due to RBAC constraints (`crds.enabled: false` in values)
- All three `verticalPodAutoscaler.enabled` flags must be `false` — nil pointer panic if VPA CRDs are not present in the cluster

Full installation steps, upgrade procedure, and ServiceMonitor inventory are in **[prometheus/README.md](prometheus/README.md)**.

---

## Grafana — Metrics Dashboards

**Directory:** [`grafana/`](grafana/README.md)

Grafana is deployed as part of the kube-prometheus-stack release and exposed via MetalLB at **`192.168.4.202:80`** (dual-stack IPv4/IPv6). The Prometheus data source is auto-configured by the chart.

Dashboards are provisioned as **ConfigMaps** in the `monitoring` namespace with the `grafana_dashboard: "1"` label. The Grafana sidecar hot-loads them within ~30 seconds of application — no pod restart required. Each application directory in this repo contains its own dashboard ConfigMap:

| Dashboard | File |
|---|---|
| MariaDB + ProxySQL | `mariadb/grafana-dashboard-mariadb.yaml` |
| SeaweedFS | `seaweedfs/grafana-dashboard-seaweedfs.yaml` |
| OpenBao | `openbao/grafana-dashboard-openbao.yaml` |

The stack also ships pre-loaded dashboards for all core Kubernetes components (nodes, workloads, etcd, API server, CoreDNS, scheduler, node-exporter).

> **Note:** Grafana state created through the UI (hand-built dashboards, annotations, user accounts) is stored in an in-pod SQLite database and is not persisted across pod restarts. All dashboards in this repo are ConfigMap-provisioned and survive restarts automatically.

Full access details, provisioning workflow, and operational commands are in **[grafana/README.md](grafana/README.md)**.

---

## MariaDB Galera — Shared Database Cluster

**Directory:** [`mariadb/`](mariadb/README.md)

A 3-node synchronous multi-master MariaDB Galera cluster, deployed via the `mariadb-operator` (the Bitnami chart was ruled out after Bitnami paywalled its images in August 2025). Three nodes run a replica, with writes acknowledged only after they commit on every node — zero data loss on single-node failure.

**Layout:** `mariadb-galera-{0,1,2}` currently on k3-node3/4/1 (galera-1 moved to node4 during the 2026-09-26 node2 rebuild; all four nodes carry the `mariadb-galera=true` label); 20 Gi `local-path` hostPath PVs per node (Galera handles replication — Longhorn is not used).

**Key bootstrap lessons:**
- CRDs must be installed from a separate `mariadb-operator-crds` chart before the operator
- `local-path` PVCs bind eagerly even with `WaitForFirstConsumer` — PVs must be pre-created with `claimRef` + `nodeAffinity` to prevent wrong-node binding
- Host directories must be pre-created as `999:999` (mysql uid/gid) via `kubectl debug node` before the pods start
- MetalLB LoadBalancer services require `ipFamilyPolicy: SingleStack` for IPv4-only addresses

Full installation steps, schema setup, Galera recovery notes, and load-test results (666 raw rows/s, ~14% ProxySQL overhead, no replication lag) are in **[mariadb/README.md](mariadb/README.md)**.

---

## ProxySQL — Database Proxy

**Directory:** [`proxysql/`](proxysql/README.md)

ProxySQL runs as 2 replicas in front of the MariaDB Galera cluster, providing a single connection endpoint for both in-cluster workloads and external clients. It monitors `wsrep_local_state_comment` every 2 seconds and automatically re-routes writes away from a failed primary.

| Endpoint | Address | Purpose |
|---|---|---|
| In-cluster | `proxysql.mariadb.svc.cluster.local:6033` | Application connections |
| External | `192.168.4.207:3306` | DBA tools / external clients |
| Admin | `proxysql-admin.mariadb.svc.cluster.local:6032` | Internal only |

**Routing:** `SELECT` → reader hostgroup (HG 30); writes and `SELECT ... FOR UPDATE` → writer (HG 10); backup writers promoted automatically to HG 10 on failure.

A `proxysql_exporter` sidecar feeds connection-pool metrics to the MariaDB Grafana dashboard. Full config, routing rules, upgrade procedure, and operational commands are in **[proxysql/README.md](proxysql/README.md)**.

---

## OpenBao — Secrets Management

**Directory:** [`openbao/`](openbao/README.md)

OpenBao is an open-source fork of HashiCorp Vault, deployed as a 3-node Raft HA cluster. It provides secrets storage, dynamic credentials, and Kubernetes pod authentication for workloads in the cluster.

**Unseal:** OpenBao 2.7.1 (chart 0.30.2, rebuilt 2026-10-05) uses **static auto-unseal** (seal key in Secret `openbao/openbao-static-seal`) — pods unseal themselves after restarts. Recovery keys (5 shares, threshold 3) are held off-site; the initial root token was revoked and admin login is via Zitadel OIDC. External Secrets Operator syncs `secret/k8s/*` into Kubernetes (ClusterSecretStore `openbao`).

```bash
kubectl exec -n openbao openbao-0 -- bao status          # check
```

**Upgrade note:** The StatefulSet uses `OnDelete` update strategy — after `helm upgrade`, pods must be deleted manually (they auto-unseal on start).

Metrics use the `vault_` prefix (Vault-compatible telemetry). Full installation, auth methods, test suite (15 assertions), and common commands are in **[openbao/README.md](openbao/README.md)**.

---

## Ghost Blog

**Directory:** [`ghost/`](ghost/README.md)

Ghost 6.65.0 (`ghost:6.65.0-alpine`) served at **https://blog.geekstyle.net** via the Cloudflare Tunnel → ingress-nginx (TLS terminates at Cloudflare); the `/ghost` admin is behind Cloudflare Access. Uses a dedicated standalone MariaDB (not the Galera cluster) in the `ghost` namespace, with content on a Longhorn RWO PVC.

| Detail | Value |
|---|---|
| External IP | `192.168.4.204` (MetalLB, LAN only) |
| Database | Standalone MariaDB 10.11 in `ghost` namespace |
| Content storage | Longhorn 5 Gi RWO PVC |
| Daily backup | `ghost-db-backup` CronJob → SeaweedFS S3 `ghost-backups` bucket, 30-day retention |

Longhorn RecurringJob `ghost-daily-snapshot` snapshots both Ghost volumes daily.

Full deployment manifests, security headers config, backup CronJob, and test suite (29 assertions, 29/29 passing) are in **[ghost/README.md](ghost/README.md)**.

---

## SeaweedFS — Distributed Object Storage

**Directory:** [`seaweedfs/`](seaweedfs/README.md)

SeaweedFS is deployed in HA mode across all four cluster nodes, providing S3-compatible object storage with a distributed architecture. It was added after the core cluster was running and complements Longhorn (which handles block storage for stateful workloads) by providing a high-throughput, S3-compatible object store for application data.

**Architecture highlights:**
- 3× Master pods (Raft consensus; nodeSelector `seaweedfs-control=true`, currently on k3-node3/4/1) + 3× Filer pods + 4× Volume pods (one per node)
- Filer metadata stored in MariaDB Galera via ProxySQL — all three filers share a consistent namespace
- `replication=001`: 2 copies of every object on different volume servers
- No Longhorn overhead — all pods use `hostPath` local NVMe for maximum I/O

**S3 endpoint:** `192.168.4.208:8333` (MetalLB LoadBalancer)

**Measured throughput** (ARM Rockchip, boto3 persistent connections):

| Object Size | Upload | Download |
|---|---|---|
| 4 KB | ~100 ops/s | ~174 ops/s |
| 1 MB | ~42 MB/s | ~131 MB/s |
| 32 MB | ~63 MB/s | ~88 MB/s |

Full installation steps, Helm values, known bootstrap failures, and load-test results are documented in **[seaweedfs/README.md](seaweedfs/README.md)**.

---

## AI Services — Coding LLM + Translation Stack

**Directory:** [`ai-services/`](ai-services/)

A self-hosted AI stack running entirely on the cluster — coding LLM inference via both CPU and NPU paths, plus multilingual translation. No cloud dependency, no GPU required.

| Component | Node | Details |
|---|---|---|
| Ollama | k3-node4 | CPU inference server; `qwen2.5-coder:3b` Q4_K_M (~1.9 GB on disk, ~4 GB RAM) |
| RKLLaMA | k3-node4 | NPU inference server; `deepseek-coder-1.3b` W8A8 RKLLM (1.37 GB, 3 NPU cores) and `Qwen2.5-3B-Coder-Instruct` W8A8 RKLLM (3.5 GB) available |
| LiteLLM | k3-node3 | OpenAI-compatible proxy; routes to Ollama (CPU) and RKLLaMA (NPU) |
| LibreTranslate | k3-node2 | Translation API; Argos Translate OPUS-MT models for en/es/fr/de/zh |

**Endpoints:**
- `http://ai.geekstyle.net` — LiteLLM OpenAI-compatible API (Bearer token auth)
- `http://translate.geekstyle.net` — LibreTranslate REST API

**Node placement rationale:** Ollama and RKLLaMA are both pinned to k3-node4 (worker-only node, no etcd/Galera overhead) to maximise RAM headroom for model weights. LibreTranslate runs on k3-node2 and LiteLLM floats to k3-node3 via affinity rules.

### Benchmark Results

*Full methodology and raw results: [`ai-services/benchmark-results.md`](ai-services/benchmark-results.md)*

**Translation (LibreTranslate, en→es, medium text):**

| Metric | Value |
|---|---|
| p50 latency | 8 ms |
| Throughput at p50 | ~34,000 chars/s |
| p95 (cold model) | up to ~3 s (warm-up hook mitigates this) |

**Coding inference (medium prompt, 2026-05-15):**

| Endpoint | Backend | Tok/s | Notes |
|---|---|---|---|
| `qwen2.5-coder:3b` via Ollama | CPU Q4_K_M | **5.9** | Pure decode throughput (Ollama `eval_duration`) |
| `qwen2.5-coder:3b` via LiteLLM | CPU Q4_K_M | **5.5** | Wall-clock via proxy |
| `qwen2.5-coder:3b-npu` via LiteLLM | NPU W8A8 3.5 GB | **4.3** | Memory-bandwidth limited; 27% behind CPU |
| `deepseek-coder:1.3b-npu` via LiteLLM | NPU W8A8 1.37 GB | **9.0** ★ | 53% faster than CPU |

★ Fully automated — benchmark unloads/reloads each NPU model before testing.

> **NPU finding:** Model size is the key variable. `qwen2.5-coder:3b-npu` at 3.5 GB saturates LPDDR5 bandwidth and trails CPU by 27%. `deepseek-coder:1.3b-npu` at 1.37 GB fits within bandwidth headroom and beats CPU by 53%. **Recommended NPU model: `deepseek-coder:1.3b-npu`** (9.0 tok/s, 1.37 GB, all 3 NPU cores).

**Manifests:**
- `ollama.yaml` — Namespace, PVC, StatefulSet, Service
- `rkllama.yaml` — Deployment (privileged, NPU access), PVC, Service
- `litellm.yaml` — Secret, ConfigMap, Deployment, Service, Ingress
- `libretranslate.yaml` — PVC, Deployment (with warm-up hook), Service, Ingress
- `open-webui.yaml` — Chat UI, PVC, Deployment, Service, Ingress
- `ollama-pull-job.yaml` — One-shot Job to pull Ollama model
- `rkllama-model-job.yaml` — One-shot Job to download RKLLM model from HuggingFace
- `benchmark.yaml` — Automated benchmark Job covering translation + CPU + NPU inference

### Chat UI — Open WebUI

A browser-based chat interface at `https://chat.geekstyle.net`. Backed by LiteLLM, so all
models are available via the model dropdown.

**Setup (first time):**

```bash

> **Version (2026-12-25):** Open WebUI **v0.14.3** on all five instances (chat and the four Hermes front ends; primary test instance first, the shared one last), from 0.14.0. 0.14.1, 0.14.2 and 0.14.3 all contain security fixes; 0.14.1 and 0.14.2 also change the database, so going back means restoring the backup. Before each: `webui.db` copy with SQLite's backup API (`webui.db.bak-20261225-v0.14.0`, `integrity_check` ok) and a Longhorn snapshot (`<deployment>-pre-0-14-3`). Alembic `3b7e1c9a5f20` → `a8c3e5f2d917`. After each: version, `/health`, `/health/db`, same user/chat/message/file counts, SSO redirect. **Behaviour changes in 0.14.2:** everyone signs in again once (HTTP-only cookies); the reverse proxy must pass the original HTTPS scheme (ingress-nginx does, `use-forwarded-headers: "true"`). **In 0.14.1:** memories saved in a shared folder become visible to everyone who can open it (no folders existed here). **`CORS_ALLOW_ORIGIN` (same day):** each instance now accepts cross-site requests only from its own address. The default `*` lets a page on any sibling subdomain read a signed-in user's chats. Check: a request with another site's `Origin` gets no `access-control-allow-origin` header, and `/ws/socket.io/` answers it with 400.
>
> **Earlier (2026-12-11):** Open WebUI **v0.14.0** on all four instances (chat and the three Hermes front ends; cheshire first, luna last), from 0.13.5. The release includes security fixes and database migrations. Before each upgrade: a `webui.db` backup with SQLite's backup API (`webui.db.bak-20261211-v0.13.5`, `integrity_check` ok) and a Longhorn snapshot (`<instance>-pre-0-14-0`, label `purpose=pre-open-webui-0-14-0`). Migrations ended at alembic `3b7e1c9a5f20`. One of them hashes stored API keys, and an existing key still worked afterwards (HTTP 200). The task model setting moved to `system_model.external` and kept its value. `TASK_MODEL` and the `RAG_*` env names still work, and none of them are used here. `X-OpenWebUI-User-*` header forwarding is unchanged. `/health/db` now returns 503 when the database is down.
>
> **Earlier (2026-10-27):** Open WebUI **v0.12.4** (from 0.11.4; security fixes). Checked first: no use of the env vars changed in 0.12.x, Direct Integrations off with no saved tool servers. Verified: health 200, LiteLLM reachable (3 models), ingress serves `chat.geekstyle.net`. **DNS (2026-11-16):** Cloudflare DNS-only A `chat.geekstyle.net` → `192.168.4.201` (private ingress IP, same pattern as argocd), so no hosts entry is needed any more.


# Deploy
kubectl apply -f ai-services/open-webui.yaml

# Check it's running
kubectl get pod -n ai-services -l app=open-webui
kubectl logs -n ai-services -l app=open-webui --tail=20
```

Open `https://chat.geekstyle.net` in a browser and sign in with Zitadel SSO (see the Auth note below).

**Using the chat:**

1. The model dropdown (top-left of the chat window) shows all LiteLLM models:
   - `deepseek-coder:1.3b-npu` — **recommended** (9.0 tok/s NPU, fastest)
   - `qwen2.5-coder:3b-npu` — larger NPU model (4.3 tok/s)
   - `qwen2.5-coder:3b` — CPU fallback (5.9 tok/s, always available)
2. Type a message and hit Enter or click Send
3. Expect the first token in ~30–60 s for NPU models (cold model load); subsequent messages in the same session are faster

**Useful admin URL:** `https://chat.geekstyle.net/admin/settings` — configure default system
prompts, model parameters, and user management.

**Upgrade:**

The image is pinned by digest, so a rollout restart does **not** upgrade. Back up `webui.db` from the PVC first, bump the pinned digest in `ai-services/open-webui.yaml`, then apply it. User data persists in the Longhorn PVC.


> **Auth (2026-09-30):** Open WebUI now requires login — **SSO only** via Zitadel ("geekstyle (Google)"; homelab
> project grant required). Was `WEBUI_AUTH=false` (no login, everyone admin). The former auto-admin
> `admin@localhost` was re-emailed to the owner so the first SSO login merges into it
> (`OAUTH_MERGE_ACCOUNTS_BY_EMAIL`); backup `webui.db.bak-pre-oidc-20260930` in the PVC. Image pinned to the v0.11.4
> digest (2026-10-08; was v0.9.5, before that `:main`; `ENABLE_OAUTH=true` pinned), strategy `Recreate` (SQLite). LAN-only `http://chat.geekstyle.net` → the Zitadel app uses
> devMode for the http redirect. Creds + `WEBUI_SECRET_KEY` in Secret `ai-services/open-webui-oidc`.
>
> **TLS (2026-11-16):** HTTPS with a Let's Encrypt cert from ClusterIssuer `letsencrypt-dns01` (Secret
> `chat-geekstyle-net-tls`, renewed by cert-manager); HTTP gets a 308 to HTTPS. `WEBUI_URL` and `OPENID_REDIRECT_URI` are
> `https://`. `WEBUI_URL` is also saved in the database (config key `webui.url`), which overrides the env var, so it was
> changed there too (backup `webui.db.bak-20261116-before-https` in the PVC). The Zitadel app lists both the http and
> https callback and logout URIs; drop the http ones (and devMode) once nobody uses http.
### API Usage (programmatic)

```bash
# CPU coding inference
curl http://ai.geekstyle.net/v1/chat/completions \
  -H "Authorization: Bearer <master-key>" \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen2.5-coder:3b","messages":[{"role":"user","content":"Write a Python hello world"}]}'

# NPU coding inference — DeepSeek-Coder 1.3B (recommended: 9.0 tok/s)
curl http://ai.geekstyle.net/v1/chat/completions \
  -H "Authorization: Bearer <master-key>" \
  -H "Content-Type: application/json" \
  -d '{"model":"deepseek-coder:1.3b-npu","messages":[{"role":"user","content":"Write a Python hello world"}]}'

# NPU coding inference — Qwen2.5-Coder 3B (larger, 4.3 tok/s)
curl http://ai.geekstyle.net/v1/chat/completions \
  -H "Authorization: Bearer <master-key>" \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen2.5-coder:3b-npu","messages":[{"role":"user","content":"Write a Python hello world"}]}'

# Translation
curl http://translate.geekstyle.net/translate \
  -H "Content-Type: application/json" \
  -d '{"q":"Hello world","source":"en","target":"es","format":"text"}'
```

---

## Hardware References

- [Turing Pi 2.5 board](https://turingpi.com/product/turing-pi-2-5/)
- [Turing RK1 compute module (16 GB)](https://turingpi.com/product/turing-rk1/?attribute_ram=16+GB)
- [Ubuntu for Turing RK1 (Joshua Riek)](https://joshua-riek.github.io/ubuntu-rockchip-download/boards/turing-rk1.html)
- [K3s documentation](https://docs.k3s.io/)
- [Longhorn documentation](https://longhorn.io/docs/)

---

<div align="center">

*Built and documented by a network/systems architect with too many nodes and not enough rack space.*

</div>
