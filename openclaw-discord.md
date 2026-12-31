<div align="center">

# Installing OpenClaw on Your Turing Pi RK1 Kubernetes Cluster

### with a Discord Front End

ARM64 • K3s • Longhorn • MetalLB • Claude AI

**October 2026 — Version 1.1**

</div>

---

## Table of Contents

- [1. Overview](#1-overview)
  - [1.1 Prerequisites](#11-prerequisites)
  - [1.2 What You Will Need](#12-what-you-will-need)
  - [1.3 Architecture](#13-architecture)
- [2. Verify ARM64 Image Compatibility](#2-verify-arm64-image-compatibility)
- [3. Set Up the Anthropic API Key](#3-set-up-the-anthropic-api-key)
  - [3.1 Create an API Key](#31-create-an-api-key)
  - [3.2 Pricing Notes](#32-pricing-notes)
- [4. Create and Configure the Discord Bot](#4-create-and-configure-the-discord-bot)
  - [4.1 Create a Discord Application](#41-create-a-discord-application)
  - [4.2 Enable Privileged Gateway Intents](#42-enable-privileged-gateway-intents)
  - [4.3 Generate the Bot Invite URL](#43-generate-the-bot-invite-url)
- [5. Create Kubernetes Namespace and Secrets](#5-create-kubernetes-namespace-and-secrets)
  - [5.1 Create the Namespace](#51-create-the-namespace)
  - [5.2 Create the Secrets](#52-create-the-secrets)
- [6. Deploy OpenClaw](#6-deploy-openclaw)
  - [6.1 Create the Deployment Manifest](#61-create-the-deployment-manifest)
  - [6.2 Apply the Manifest](#62-apply-the-manifest)
  - [6.3 Watch the Deployment](#63-watch-the-deployment)
- [7. Verify Discord Connection](#7-verify-discord-connection)
  - [7.1 Check the Logs](#71-check-the-logs)
  - [7.2 Troubleshooting: Discord Error 4014](#72-troubleshooting-discord-error-4014)
- [8. Switch the Model to Claude Sonnet (Recommended)](#8-switch-the-model-to-claude-sonnet-recommended)
  - [8.1 Update the Configuration](#81-update-the-configuration)
  - [8.2 Restart to Apply](#82-restart-to-apply)
  - [8.3 Critical: Config Overwrite Behavior](#83-critical-config-overwrite-behavior)
- [9. Security Hardening](#9-security-hardening)
- [10. Enable Web Search (Brave API)](#10-enable-web-search-brave-api)
  - [10.1 Get a Brave Search API Key](#101-get-a-brave-search-api-key)
  - [10.2 Add the Key to Kubernetes Secrets](#102-add-the-key-to-kubernetes-secrets)
- [11. Connect Signal Messaging (Optional)](#11-connect-signal-messaging-optional)
  - [11.1 Prerequisites](#111-prerequisites)
  - [11.2 Register Signal with a Google Voice Number](#112-register-signal-with-a-google-voice-number)
  - [11.3 Enable Signal in OpenClaw](#113-enable-signal-in-openclaw)
  - [11.4 Link the Device](#114-link-the-device)
- [12. Operational Notes](#12-operational-notes)
  - [12.1 Persistent State](#121-persistent-state)
  - [12.2 Updating OpenClaw](#122-updating-openclaw)
  - [12.3 Viewing Logs](#123-viewing-logs)
  - [12.4 Web UI Access](#124-web-ui-access)
  - [12.5 Configuration File](#125-configuration-file)
  - [12.6 Resource Usage](#126-resource-usage)
- [13. Cleanup](#13-cleanup)
- [14. Quick Reference](#14-quick-reference)
- [15. Troubleshooting Summary](#15-troubleshooting-summary)

---

## 1. Overview

OpenClaw is an open-source AI personal assistant that connects to messaging platforms like Discord, Telegram, and WhatsApp. It uses large language models (Anthropic Claude, OpenAI, etc.) to respond to messages, execute tasks, browse the web, manage files, and run code autonomously.

This guide walks through deploying OpenClaw on a Turing Pi 2.5 K3s cluster with RK1 ARM64 compute modules, using Discord as the messaging front end and Anthropic Claude as the LLM provider. The deployment uses raw Kubernetes manifests rather than Helm charts for transparency and control.

### 1.1 Prerequisites

This guide assumes the following are already configured on your Turing Pi 2.5:

- **K3s HA cluster** — 3 server nodes + 1 worker node running K3s with embedded etcd

- **Longhorn** — distributed storage provisioner installed and healthy, **with the multipathd blacklist in place** (vendor `IET`, product `VIRTUAL-DISK`; see the build guide §3.7). Without it, multipathd grabs the Longhorn iSCSI device and the PVC fails with EIO. On this cluster that caused a 35-day OpenClaw crashloop.

- **MetalLB** — configured with an IPAddressPool and L2Advertisement for LoadBalancer services

- **kubectl access** — from any node or workstation with cluster credentials

### 1.2 What You Will Need

- **Anthropic API key** — from console.anthropic.com (pay-as-you-go, separate from Claude chat subscription)

- **Discord bot token** — from discord.com/developers/applications

- **Discord server** — where you will invite the bot

### 1.3 Architecture

The deployment consists of a single-replica Deployment running the official OpenClaw container image, a Longhorn PersistentVolumeClaim for state persistence, and a MetalLB LoadBalancer Service for optional web UI access. The Discord bot connects outbound from the pod to Discord’s gateway, so no inbound network access is required for messaging.

|                     |                                                              |
|---------------------|--------------------------------------------------------------|
| **Component**       | **Details**                                                  |
| **Container Image** | ghcr.io/openclaw/openclaw:latest (multi-arch: amd64 + arm64) |
| **Namespace**       | openclaw                                                     |
| **Storage**         | 10 Gi Longhorn PVC at /home/node/.openclaw                   |
| **Service**         | LoadBalancer (MetalLB) on port 18789                         |
| **LLM Provider**    | Anthropic Claude (Sonnet; live: `anthropic/claude-sonnet-4-6`) |
| **Messaging**       | Discord bot (outbound WebSocket connection)                  |
| **Container User**  | UID 1000 (node)                                              |
| **Resource Limits** | 250m–1000m CPU, 512 Mi–2 Gi RAM                              |

## 2. Verify ARM64 Image Compatibility

Before deploying, confirm that the official OpenClaw container image includes an ARM64 variant. The Turing Pi RK1 modules use Rockchip RK3588 ARM64 processors, and running an amd64-only image will fail with an exec format error.

```bash
# Check the multi-arch manifest
docker manifest inspect ghcr.io/openclaw/openclaw:latest
```
Look for a platform entry with architecture: arm64. The output should include both amd64 and arm64 manifests.


> **✅ CHECKPOINT: ARM64 image available**
> **Run:**
> docker manifest inspect ghcr.io/openclaw/openclaw:latest | grep arm64
> **Expected:**
> *Output should contain: "architecture": "arm64"*


## 3. Set Up the Anthropic API Key

OpenClaw uses the Anthropic API to communicate with Claude. This is a separate service from the Claude chat subscription at claude.ai and uses pay-as-you-go pricing.

### 3.1 Create an API Key

1.  Go to **console.anthropic.com** and sign in (or create an account)

2.  Navigate to **API Keys** in the left sidebar

3.  Click **Create Key** and give it a descriptive name (e.g., openclaw-k3s)

4.  Copy the key immediately — it will not be shown again

### 3.2 Pricing Notes

The Anthropic API charges per token consumed. There is no monthly subscription fee: you only pay for what you use. Prices differ by model (Opus > Sonnet > Haiku) and change over time, so check the current rates on Anthropic's pricing page before choosing a model: https://www.anthropic.com/pricing (API section) or https://docs.anthropic.com/en/docs/about-claude/pricing.

> *Note (October 2026):* this section used to have a price table. It was removed because the figures were out of date. Always check the pricing page instead.

**Important:** OpenClaw defaults to Claude Opus (the most expensive model). Section 8 covers how to switch to Sonnet after deployment.

## 4. Create and Configure the Discord Bot

### 4.1 Create a Discord Application

5.  Go to **discord.com/developers/applications**

6.  Click **New Application** and name it (e.g., “Cheshire” or “OpenClaw”)

7.  Go to the **Bot** section in the left sidebar

8.  Click **Reset Token** and copy the bot token

### 4.2 Enable Privileged Gateway Intents

This is critical — without the Message Content Intent, the bot will crash with Discord error 4014.

9.  In the Bot section, scroll to **Privileged Gateway Intents**

10. Enable **Message Content Intent** (toggle ON)

11. Optionally enable **Presence Intent** and **Server Members Intent**

12. Click **Save Changes**


> **✅ CHECKPOINT: Message Content Intent enabled**
> **Run:**
> Visually confirm all three Privileged Gateway Intents are toggled ON with green indicators in the Discord Developer Portal
> **Expected:**
> *All toggles green, Save Changes clicked*


### 4.3 Generate the Bot Invite URL

13. Go to **OAuth2 → URL Generator** in the left sidebar

14. Under Scopes, check **bot**

15. Under Bot Permissions, check **Send Messages**, **Read Message History**, and **View Channels**

16. Copy the generated URL and open it in your browser

17. Select your Discord server and click **Authorize**


> **✅ CHECKPOINT: Bot appears in Discord server**
> **Run:**
> Check the member list in your Discord server
> **Expected:**
> *Bot appears as offline member (it will come online after deployment)*


## 5. Create Kubernetes Namespace and Secrets

### 5.1 Create the Namespace

```bash
kubectl create namespace openclaw
```

> **✅ CHECKPOINT: Namespace exists**
> **Run:**
> kubectl get namespace openclaw
> **Expected:**
> *Status: Active*


### 5.2 Create the Secrets

Store your API key and Discord token as a Kubernetes Secret. Replace the placeholder values with your actual keys:

```bash
kubectl create secret generic openclaw-secrets -n openclaw \
  --from-literal=ANTHROPIC_API_KEY='sk-ant-your-key-here' \
  --from-literal=DISCORD_BOT_TOKEN='your-discord-bot-token-here'
```

> **✅ CHECKPOINT: Secret created with both keys**
> **Run:**
> kubectl get secret openclaw-secrets -n openclaw -o jsonpath='{.data}' | tr ',' '\n'
> **Expected:**
> *Output shows both ANTHROPIC_API_KEY and DISCORD_BOT_TOKEN as base64-encoded values*


## 6. Deploy OpenClaw

### 6.1 Create the Deployment Manifest

Create a file called openclaw-deploy.yaml with the following content. This includes a PersistentVolumeClaim (Longhorn), a Deployment with an init container for permissions, and a LoadBalancer Service (MetalLB).

**Key design decisions explained:**

- **Init container:** Longhorn PVCs mount as root-owned. OpenClaw runs as UID 1000 (node user). The Alpine init container runs chown -R 1000:1000 to fix ownership before the main container starts.

- **No liveness/readiness probes:** OpenClaw’s gateway binds to 127.0.0.1 only and does not accept external HTTP requests. Standard Kubernetes probes cannot reach it. The Discord connection is outbound, so probe failures are harmless for the bot functionality.

- **Recreate strategy:** OpenClaw is stateful and single-instance. Recreate ensures the old pod releases the Longhorn volume before the new pod starts.

- **Security context:** The pod runs as UID 1000 with seccomp RuntimeDefault profile, dropped Linux capabilities, and allowPrivilegeEscalation: false. This prevents container escape and restricts syscalls to a safe default set.

```bash
cat <<'EOF' > openclaw-deploy.yaml
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: openclaw-data
  namespace: openclaw
spec:
  accessModes:
    - ReadWriteOnce
  storageClassName: longhorn
  resources:
    requests:
      storage: 10Gi
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: openclaw
  namespace: openclaw
  labels:
    app: openclaw
spec:
  replicas: 1
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app: openclaw
  template:
    metadata:
      labels:
        app: openclaw
    spec:
      initContainers:
        - name: fix-permissions
          image: alpine:3.19
          imagePullPolicy: IfNotPresent
          # chmod: OpenClaw >= 2026.11 refuses a world-writable /tmp without the sticky bit (emptyDir is 0777)
          command: ["sh", "-c", "chown -R 1000:1000 /data && chmod 1777 /tmp"]
          volumeMounts:
            - name: data
              mountPath: /data
            - name: tmp
              mountPath: /tmp
      securityContext:
        runAsUser: 1000
        runAsGroup: 1000
        fsGroup: 1000
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: openclaw
          # pinned (tag + digest); bump deliberately and run `openclaw doctor --fix` after each jump
          image: ghcr.io/openclaw/openclaw:2026.12.22@sha256:dd00c94d73eb53d490a149841f0f4dd09781b3cc0f2ce282f9a89f404b75ce20
          imagePullPolicy: IfNotPresent
          securityContext:
            allowPrivilegeEscalation: false
            runAsNonRoot: true
            capabilities:
              drop:
                - ALL
          ports:
            - containerPort: 18789
              name: gateway
          envFrom:
            - secretRef:
                name: openclaw-secrets
          env:
            - name: NODE_ENV
              value: "production"
          volumeMounts:
            - name: data
              mountPath: /home/node/.openclaw
          resources:
            requests:
              cpu: 250m
              memory: 512Mi
            limits:
              cpu: 1000m
              memory: 2Gi
      volumes:
        - name: data
          persistentVolumeClaim:
            claimName: openclaw-data
---
apiVersion: v1
kind: Service
metadata:
  name: openclaw
  namespace: openclaw
  annotations:
    metallb.io/address-pool: default-pool
    metallb.io/loadBalancerIPs: 192.168.4.203
spec:
  type: LoadBalancer
  selector:
    app: openclaw
  ports:
    - name: gateway
      port: 18789
      targetPort: 18789
EOF
```
**Note:** Adjust the MetalLB IP address (192.168.4.203) and the address-pool name (default-pool) to match your cluster’s MetalLB configuration. Check your pool name with: kubectl get ipaddresspool -A

**MetalLB pitfalls (from this cluster):**
- Use the `metallb.io/*` annotations. The older `metallb.universe.tf/*` keys are deprecated (migrated here 2026-04-03).
- This Service is SingleStack IPv4 by default. If you request an IPv4 *and* an IPv6 address on a SingleStack Service (`192.168.4.203,fd00::203`), MetalLB cannot satisfy it and EXTERNAL-IP stays `<pending>`. That happened here for 37 days. For both addresses, also set `spec.ipFamilyPolicy: PreferDualStack` and `ipFamilies: [IPv4, IPv6]`.

### 6.2 Apply the Manifest

```bash
kubectl apply -f openclaw-deploy.yaml
```
### 6.3 Watch the Deployment

```bash
kubectl get pods -n openclaw -w
```
You should see the init container (fix-permissions) run first, then the main container (openclaw) start. The image is approximately 1.1 GB, so the first pull may take 30–60 seconds.


> **✅ CHECKPOINT: Pod is Running**
> **Run:**
> kubectl get pods -n openclaw
> **Expected:**
> *STATUS: Running, READY: 1/1 (may show 0/1 briefly during startup)*



> **✅ CHECKPOINT: No permission errors in logs**
> **Run:**
> kubectl logs -n openclaw deployment/openclaw -c openclaw --tail=20 | grep -i 'EACCES\|permission'
> **Expected:**
> *No output (no permission errors). If you see EACCES errors, the init container did not run properly.*


## 7. Verify Discord Connection

### 7.1 Check the Logs

```bash
kubectl logs -n openclaw deployment/openclaw -c openclaw --tail=15
```
Look for these key lines in the output:

- \[discord\] logged in to discord as \<bot-id\> — confirms successful Discord connection

- \[gateway\] agent model: anthropic/claude-opus-4-6 — confirms the LLM provider is configured

- \[gateway\] listening on ws://127.0.0.1:18789 — confirms the gateway started (localhost binding is normal)

### 7.2 Troubleshooting: Discord Error 4014

If you see the following error, the Message Content Intent is not enabled:

```bash
[discord] gateway: WebSocket connection closed with code 4014
[discord] gateway error: Error: Fatal Gateway error: 4014
```
Fix: Return to the Discord Developer Portal → Bot → Privileged Gateway Intents and confirm Message Content Intent is toggled ON. Click Save Changes, then restart the pod:

```bash
kubectl rollout restart deployment/openclaw -n openclaw
```

> **✅ CHECKPOINT: Discord bot responds**
> **Run:**
> Send a message in your Discord server: @YourBotName hello
> **Expected:**
> *Bot responds with an introduction message within 10–20 seconds. If no response, check logs for errors.*


## 8. Switch the Model to Claude Sonnet (Recommended)

By default, OpenClaw uses Claude Opus, which costs more per token than Sonnet (see the pricing page linked in Section 3.2). For personal/home lab use, Sonnet provides excellent quality at lower cost. The live deployment on this cluster runs `anthropic/claude-sonnet-4-6` (as of 2026-09-26).

### 8.1 Update the Configuration

This command sets the model and the Discord group policy. It also makes sure `gateway.mode` is set, which current OpenClaw releases require (see Section 8.3):

```bash
kubectl exec -n openclaw deployment/openclaw -c openclaw -- \
  node -e "
    const fs = require('fs');
    const cfg = JSON.parse(fs.readFileSync('/home/node/.openclaw/openclaw.json'));
    cfg.agents = cfg.agents || {};
    cfg.agents.defaults = cfg.agents.defaults || {};
    cfg.agents.defaults.model = { primary: 'anthropic/claude-sonnet-4-5-20250929' };
    cfg.channels = cfg.channels || {};
    cfg.channels.discord = cfg.channels.discord || {};
    cfg.channels.discord.groupPolicy = 'open';
    cfg.gateway = cfg.gateway || {};
    cfg.gateway.mode = cfg.gateway.mode || 'local';
    if (cfg.meta) delete cfg.meta.configMode;  // removed from the schema; a stale key breaks startup
    fs.writeFileSync('/home/node/.openclaw/openclaw.json', JSON.stringify(cfg, null, 2));
    console.log('Config updated: Sonnet model, open groupPolicy, gateway.mode');
  "
```
### 8.2 Restart to Apply

```bash
kubectl rollout restart deployment/openclaw -n openclaw
```
Wait 30–40 seconds for the pod to stabilize, then verify:

```bash
kubectl logs -n openclaw deployment/openclaw -c openclaw --tail=10 | grep model
```

> **✅ CHECKPOINT: Model is Sonnet**
> **Run:**
> kubectl logs -n openclaw deployment/openclaw -c openclaw --tail=10 | grep model
> **Expected:**
> *Output shows: [gateway] agent model: anthropic/claude-sonnet-4-5-20250929*



> **✅ CHECKPOINT: Pod is stable (no crash loops)**
> **Run:**
> kubectl get pods -n openclaw
> **Expected:**
> *STATUS: Running, RESTARTS: 0 (or 1 from the rollout). If RESTARTS keeps increasing, check logs for Discord 4014 error.*


### 8.3 Critical: Config Overwrite Behavior

**Warning:** OpenClaw can overwrite your configuration file on restart. When the pod detects a change in environment variables (such as adding a new API key to the Kubernetes Secret), the startup process may regenerate openclaw.json from scratch, discarding any manual edits you have made.

When this happens, you will see a log line like:

```bash
Config overwrite: /home/node/.openclaw/openclaw.json (sha256 ... -> ...)
```
The overwrite resets settings to defaults, which means your model choice (Sonnet) reverts to Opus, the Discord groupPolicy changes from open to allowlist (breaking Discord bot responses), and any installed skills are removed.

**`meta.configMode` no longer exists.** Earlier versions of this guide set `meta.configMode = 'merge'` to stop the overwrite. Newer OpenClaw releases dropped that key from the config schema, and a leftover `configMode` stopped the pod from starting (removed on this cluster 2026-04-02). Don't set it. If your config still has it, delete it; the Section 8.1 command does that.

If your bot stops responding after a restart, check for this overwrite message in the logs. To recover, re-run the command in Section 8.1 and restart the deployment. Keep a copy of a known-good `openclaw.json` (for example `openclaw.json.bak-<date>` on the PVC) before any change to the Secret or the image.

**After an image upgrade** (especially with `:latest`), the config on the PVC can be older than what the new release expects. On this cluster the 2026.2.x → 2026.9.x jump (2026-09-26) caused a crashloop for two reasons:
1. `existing config is missing gateway.mode` → add `"gateway": {"mode": "local"}` (the Section 8.1 command does this).
2. `Auth profile store … requires legacy credential migration` → scale the Deployment to 0, run `openclaw doctor --fix --non-interactive` in a one-off pod using the same image, Secret and PVC (command `sleep`, then exec the doctor), and scale back to 1. Back up `~/.openclaw` first.

**Backup:** OpenClaw saves the previous config as openclaw.json.bak before overwriting. You can inspect it with:

```bash
kubectl exec -n openclaw deployment/openclaw -c openclaw -- \
  cat /home/node/.openclaw/openclaw.json.bak
```

> **✅ CHECKPOINT: Config matches the current schema**
> **Run:**
> kubectl exec -n openclaw deployment/openclaw -c openclaw -- grep -E '"configMode"|"mode"' /home/node/.openclaw/openclaw.json
> **Expected:**
> *No `configMode` line; a `"mode": "local"` line is present (under `gateway`)*


## 9. Security Hardening

OpenClaw is an AI agent with broad capabilities including shell execution, file system access, and browser automation. Securing the container and its network exposure is essential, especially on a home lab cluster that may share the network with other devices.

### 10.1 Security Audit Findings

OpenClaw includes a built-in security audit feature. Running the audit on a default deployment surfaces the following areas for attention. Each is addressed in this section.

|                       |                                          |                       |                                                                |
|-----------------------|------------------------------------------|-----------------------|----------------------------------------------------------------|
| **Finding**           | **Risk**                                 | **Status**            | **Mitigation**                                                 |
| **Seccomp Profile**   | Container can make unrestricted syscalls | **Fixed in manifest** | seccompProfile: RuntimeDefault applied at pod level            |
| **No New Privileges** | Processes could escalate privileges      | **Fixed in manifest** | allowPrivilegeEscalation: false, capabilities dropped          |
| **Network Exposure**  | Gateway binds to localhost only          | **Acceptable**        | Discord is outbound; web UI via port-forward only              |
| **Backup Status**     | No external backups configured           | **Recommended**       | Configure Longhorn recurring snapshots (Section 9.4)           |
| **Update Policy**     | No automated update cadence              | **Recommended**       | Pin image tags or use scheduled rollout restarts (Section 9.5) |
| **CLI Access**        | openclaw CLI returns permission denied   | **Non-issue**         | PATH issue inside container; does not affect runtime security  |

### 9.2 Pod Security Context (Applied in Manifest)

The deployment manifest in Section 6 includes a hardened security context. These settings are applied automatically when you deploy using the provided YAML:

- **runAsUser: 1000 / runAsGroup: 1000** — container runs as the unprivileged node user, never root

- **fsGroup: 1000** — ensures the Longhorn volume is group-accessible to the container user

- **seccompProfile: RuntimeDefault** — applies the container runtime’s default seccomp filter, which blocks dangerous syscalls like reboot, mount, and kernel module operations while allowing normal application behavior

- **allowPrivilegeEscalation: false** — prevents any process inside the container from gaining more privileges than its parent (blocks setuid/setgid binaries)

- **runAsNonRoot: true** — Kubernetes will refuse to start the container if the image tries to run as UID 0

- **capabilities.drop: ALL** — removes all Linux capabilities (NET_RAW, SYS_ADMIN, etc.), limiting the container to pure unprivileged operation


> **✅ CHECKPOINT: Security context is applied**
> **Run:**
> kubectl get pod -n openclaw -l app=openclaw -o jsonpath='{.items[0].spec.securityContext}'
> kubectl get pod -n openclaw -l app=openclaw -o jsonpath='{.items[0].spec.containers[0].securityContext}'
> **Expected:**
> *First command shows runAsUser:1000, seccompProfile. Second shows allowPrivilegeEscalation:false, runAsNonRoot:true, drop:[ALL]*


### 12.3 Network Isolation

OpenClaw’s gateway binds to 127.0.0.1 only, which means the MetalLB LoadBalancer IP does not actually expose the web UI. The Discord bot connects outbound to Discord’s servers. No inbound connections are required for the bot to function.

For additional network isolation, you can optionally apply a NetworkPolicy that restricts the pod’s egress to only DNS and HTTPS:

```bash
cat <<'EOF' > openclaw-netpol.yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: openclaw-egress
  namespace: openclaw
spec:
  podSelector:
    matchLabels:
      app: openclaw
  policyTypes:
    - Egress
  egress:
    # Allow DNS
    - to: []
      ports:
        - protocol: UDP
          port: 53
        - protocol: TCP
          port: 53
    # Allow HTTPS (Discord API, Anthropic API)
    - to: []
      ports:
        - protocol: TCP
          port: 443
EOF
kubectl apply -f openclaw-netpol.yaml
```
**Note:** This NetworkPolicy blocks all non-DNS/HTTPS egress. If OpenClaw needs to access other services (e.g., HTTP on port 80, or other cluster services), add additional egress rules.

### 9.4 Longhorn Backup and Snapshots

Longhorn replicates data across nodes, protecting against single-node failure. However, replication does not protect against accidental deletion, data corruption, or cluster-wide failures. Configure recurring snapshots for the OpenClaw volume:

```bash
cat <<'EOF' > openclaw-snapshot-job.yaml
apiVersion: longhorn.io/v1beta2
kind: RecurringJob
metadata:
  name: openclaw-daily-snapshot
  namespace: longhorn-system
spec:
  name: openclaw-daily-snapshot
  task: snapshot
  cron: "0 2 * * *"
  retain: 7
  concurrency: 1
  labels:
    app: openclaw
EOF
kubectl apply -f openclaw-snapshot-job.yaml
```
Then label the OpenClaw PVC to attach the recurring job:

```bash
kubectl label pvc openclaw-data -n openclaw \
  recurring-job.longhorn.io/source=enabled \
  recurring-job-group.longhorn.io/default=enabled
```
This creates daily snapshots at 2:00 AM and retains the last 7 days. For offsite backups, configure a Longhorn backup target (S3-compatible storage) in the Longhorn UI.

### 9.5 Update Policy

**Pinned since 2026-11-21**, to `2026.12.22` since 2026-12-31 (before that `2026.11.35` and `2026.11.6`) (tag + digest, `imagePullPolicy: IfNotPresent`) after `:latest` broke it a second time (Section 9.6). Before that the deployment used `:latest` with `Always`, so any rollout restart or pod reschedule pulled the newest version. On this cluster, `:latest` silently jumped from 2026.2.25 to 2026.9.x on a reschedule and broke the stored config (see Section 8.3). For a more controlled update policy, consider:

- **Pin to a specific version tag** (done) and update deliberately: bump the core image **and** the npm-installed Discord plugin (`openclaw plugins update discord`) to the same version, then run `openclaw doctor --fix`

- **Scheduled rollout restart** — create a CronJob that restarts the deployment weekly to pick up new images:

```bash
cat <<'EOF' > openclaw-auto-update.yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: openclaw-updater
  namespace: openclaw
spec:
  schedule: "0 4 * * 0"  # Every Sunday at 4 AM
  jobTemplate:
    spec:
      template:
        spec:
          serviceAccountName: openclaw-updater
          containers:
            - name: updater
              image: bitnami/kubectl:latest
              command:
                - kubectl
                - rollout
                - restart
                - deployment/openclaw
                - -n
                - openclaw
          restartPolicy: OnFailure
EOF
# Note: requires a ServiceAccount with deployment/patch permissions
```

### 9.6 Incident 2026-11-19 → 2026-11-21: stale gateway lock after an unpinned upgrade

**Symptom:** pod in CrashLoopBackOff for ~43 h (383 restarts). Each start waited 95 s for "the previous Gateway to release state", then exited 1.

**Cause chain:**
1. ~05:09 UTC on Nov 19 k3s restarted on node2; the running pod (`…-697f8`) was replaced without a clean shutdown, so its gateway locks stayed on the PVC (`~/.openclaw/tmp/openclaw-1000/*.lock` plus the SQLite owner lease).
2. `:latest` + `Always` pulled **2026.11.6** (previous config written by 2026.10.9). 2026.11.x won't reclaim a lock held from another container's PID namespace, so every restart gave up.
3. 2026.11.5 also retired `agents.defaults.heartbeat` (now an automation job): the config was rejected and the gateway would have run on defaults.
4. The npm-installed Discord plugin was still **2026.9.6** and imported the removed `plugin-sdk/heartbeat-runtime`, so the Discord channel crash-looped once the gateway was up.

**Fix (in order):** Longhorn snapshot `openclaw-data-pre-recover-20261121` and a local copy of `openclaw.json` on node1 (`~/openclaw-backups/`, 0600, contains secrets, never in this repo); scaled to 0; one-off pod with the same image digest and PVC; `openclaw gateway recover-lock` (inspect) then `--confirm <fingerprint>` for exactly the three dead-pod records; `openclaw doctor --lint`, then `openclaw doctor --fix --non-interactive` (agent DB schema 27 → 38, state 22 → 36, heartbeat → automation); pinned the image; added `chmod 1777 /tmp` to the init container (plugin updates refused the 0777 emptyDir); after that restart the plugin repair brought `@openclaw/discord` to 2026.11.6 and Discord connected as @Cheshire. A graceful restart now releases and retakes the lock in ~1.5 s.

**Left for the owner** (doctor security warnings, not changed): Discord `groupPolicy="open"` with no guild/channel allowlist; plaintext secret-bearing fields in `openclaw.json`; `browser.extensionRelay.allowLegacyAuth=true`. Memory search is set to provider `openai` with no API key, so new memory files aren't indexed.

**If it happens again:** `openclaw gateway recover-lock` shows the holder; only confirm once that pod is gone. 192.168.4.203:18789 refusing connections is normal (the gateway binds 127.0.0.1).

### 9.7 Incident 2026-12-07 → 2026-12-09: same stale lock after a network outage

**Symptom:** CrashLoopBackOff for about 56 h (486 restarts), with the same 95 s wait and exit 1. The holder was pod `…-lprds`,
which no longer existed (`holder 7 at openclaw-7f5f5df88d-lprds/pid-ns …, last renewed 198703 s ago`).

**Cause:** on 2026-12-07 the nodes' eth0 links went down twice, at 14:14:07 and 14:15:40 UTC. Each time the link was down
about 18 s, came up, dropped again for 2 s, then came back. This is the pattern of a Turing Pi BMC reboot resetting the
onboard switch (see `network/README`). The trigger was a BMC firmware upgrade: the BMC's
own metrics (`bmcd_firmware_last_promotion_timestamp_seconds`) put its last upgrade, to 2.59.0, at 14:16:15 UTC.
- etcd lost its leader and k3s exited on all three servers ("leaderelection lost"). systemd restarted it within about
  25 s.
- The openclaw pod on node2 (`…-lprds`, gone at about 14:15) was replaced by `…-b756d` on node3 at 14:17 without a clean
  shutdown, so its gateway locks stayed on the PVC.
- The new pod won't reclaim a lock held from another PID namespace, which is the same as in 9.6.

**Fix (2026-12-09, about 15 min):**
1. Longhorn snapshot `openclaw-data-pre-lock-recovery`.
2. Scaled the Deployment to 0 and waited for the volume to detach.
3. Ran a one-off pod `openclaw-recover`: same image digest, user, `openclaw-secrets` and PVC, running `sleep`.
4. In it, ran `openclaw gateway recover-lock --json` (inspect: the same three records as in 9.6, all from `…-lprds`),
   then `--confirm <fingerprint>` with a fresh fingerprint. The fingerprint changes on every inspection, so use the one
   from the run just before. After that, `recover-lock` reported `present: false`.
5. Ran `openclaw doctor --lint`: the state DB schema was 36/36 with no lease or custody, and the only findings were the
   three known security warnings. I did **not** run `doctor --fix` this time, because nothing needed repair and `--fix`
   could change those security settings.
6. Deleted the recovery pod and scaled back to 1.

The Doctor passed, the gateway was listening after about 60 s, `openclaw channels status` showed Discord as *running,
connected*, and there were 0 restarts afterwards.

**Prevention:** any network or k3s blip can do this again, and both incidents went unnoticed for days.
- **Done (2026-12-11):** critical alerts `OpenClawCrashLooping` (3+ restarts in 30m) and `OpenClawUnavailable` (no
  available pod for 15m) in `prometheus/alerts/cluster-health-rules.yaml`, delivered to Discord. Backtested against
  this incident: the crash-loop alert would have fired within about 20 minutes. Delivery checked with a temporary
  test rule (fired and resolved in Discord).
- **Done (2026-12-11):** automatic recovery at startup, see 9.8.

Avoid unannounced BMC reboots while the cluster is running.

### 9.8 Automatic stale-lock recovery (2026-12-11)

The live manifests are now in [`openclaw/`](openclaw/): `deployment.yaml`, `lock-recover-rbac.yaml` and
`lock-recover.mjs`, which is loaded as ConfigMap `openclaw-lock-recover`. The apply commands are at the top of
`deployment.yaml`. The Deployment in section 6 is the original version.

`lock-recover.mjs` runs `openclaw gateway recover-lock --json` and recovers (`--confirm`, with the fingerprint from the
same inspection) only if **every** holder is provably dead:
- **Holder is another pod**, for example after a network outage or node loss (9.7): the init container `lock-recover`
  asks the Kubernetes API whether that pod still exists. A 404 counts as proof, because the volume is RWO and the
  strategy is Recreate. Any other answer leaves the lock alone. The pod's ServiceAccount `openclaw` may only `get` pods
  in `openclaw`. Its token is projected into the init container only. The gateway container has no API token
  (`automountServiceAccountToken: false`), so the default token it had before is gone too.
- **Holder is this pod, but a previous container** (crash or OOM kill, different PID namespace): the gateway container's
  command runs the same script before the image's usual entrypoint. It also requires the lock to be last renewed at
  least 30 s ago, so a fast first restart skips and the next restart recovers.

Anything unexpected (an unparseable holder, an API error, a holder still alive) leaves the lock alone. The script always
exits 0, so the gateway starts as before, and `OpenClawCrashLooping` alerts if it then fails.

**Tested on 2026-12-11, after a Longhorn snapshot `openclaw-data-pre-lock-autorecover`:**
- `kill -9` on the gateway: the first restart skipped (renewed 8 s ago), the second recovered, and Discord reconnected
  with no manual step.
- `kill -9`, then scale to 0 and back to 1: the init container found the holder pod gone and recovered. Discord was
  connected again.

When bumping the image, change the tag in both containers. Check that the `recover-lock --json` output and the holder
line format (`holder N at <pod>/pid-ns N, last renewed N s ago`) are unchanged, and that the image entrypoint is still
`tini -s -- node /app/docker-entrypoint.mjs node openclaw.mjs gateway`.

## 10. Enable Web Search (Brave API)

By default, OpenClaw cannot search the web. It has a built-in Chromium browser for visiting specific URLs, but web search requires a search API key. OpenClaw uses the Brave Search API, which offers a free tier of 2,000 queries per month.

### 10.1 Get a Brave Search API Key

18. Go to **brave.com/search/api/** and create an account

19. Subscribe to the **Free** plan (2,000 queries/month, no credit card required)

20. Copy your API key from the dashboard

### 10.2 Add the Key to Kubernetes Secrets

Use kubectl patch to add the Brave API key to the existing secret without disrupting the other keys:

```bash
kubectl patch secret openclaw-secrets -n openclaw \
  -p '{"stringData":{"BRAVE_API_KEY":"your-brave-api-key-here"}}'
```
**Important:** Adding a new environment variable can trigger a config overwrite on restart (see Section 8.3). Back up `openclaw.json` first. If the logs show a `Config overwrite` line after the restart, re-run the Section 8.1 command to restore the model and Discord settings (the old `configMode: merge` setting no longer exists).

### 12.3 Restart and Verify

```bash
kubectl rollout restart deployment/openclaw -n openclaw
sleep 30 && kubectl logs -n openclaw deployment/openclaw -c openclaw --tail=5
```
After restart, verify that your settings survived the restart:


> **✅ CHECKPOINT: Config preserved after restart**
> **Run:**
> kubectl logs -n openclaw deploy/openclaw -c openclaw --tail=15 | grep -E 'model|groupPolicy|overwrite'
> **Expected:**
> *Model should still show claude-sonnet-4-5-20250929. No config overwrite line should appear. If you see an overwrite, re-run the Section 8.1 command.*


Test web search by asking the bot in Discord:

```bash
@Cheshire search the web for K3s longhorn backup best practices
```

> **✅ CHECKPOINT: Web search works**
> **Run:**
> Ask the bot to search for something in Discord or the web UI
> **Expected:**
> *Bot returns results with citations from web sources, not just its training knowledge*


### 10.4 Optional: Add the Fetch Skill

In addition to web search, you can add the Anthropic fetch MCP server skill, which gives OpenClaw the ability to retrieve and read any URL on demand:

```bash
kubectl exec -n openclaw deployment/openclaw -c openclaw -- \
  node -e "
    const fs = require('fs');
    const cfg = JSON.parse(fs.readFileSync('/home/node/.openclaw/openclaw.json'));
    cfg.agents = cfg.agents || {};
    cfg.agents.defaults = cfg.agents.defaults || {};
    cfg.agents.defaults.skills = cfg.agents.defaults.skills || [];
    if (!cfg.agents.defaults.skills.includes('@anthropic/mcp-server-fetch')) {
      cfg.agents.defaults.skills.push('@anthropic/mcp-server-fetch');
    }
    fs.writeFileSync('/home/node/.openclaw/openclaw.json', JSON.stringify(cfg, null, 2));
    console.log('Fetch skill added');
  "
 
kubectl rollout restart deployment/openclaw -n openclaw
```
## 11. Connect Signal Messaging (Optional)

OpenClaw supports Signal as a messaging channel in addition to Discord. Signal integration requires linking OpenClaw as a secondary device to a Signal account, similar to how Signal Desktop works.

### 11.1 Prerequisites

- **A dedicated phone number** — a separate number (e.g., Google Voice) is recommended so the bot has its own Signal identity, separate from your personal account

- **Signal registered on a primary device** — install Signal on a phone or tablet and register with the dedicated number. You can use Google Voice numbers for SMS verification.

- **The primary device must remain active** — Signal requires at least one primary device. If you uninstall Signal from the phone, the linked account (OpenClaw) will eventually deactivate.

### 11.2 Register Signal with a Google Voice Number

21. Install Signal on a spare phone or tablet

22. During registration, enter your Google Voice number

23. Signal sends a verification SMS to Google Voice — check your Google Voice app or inbox for the code

24. Complete registration with the verification code

25. Once registered, keep Signal installed on this device (it must remain the primary device)

### 11.3 Enable Signal in OpenClaw

Enable the Signal plugin in OpenClaw’s configuration. OpenClaw will generate a linking URI or QR code that you scan from the Signal app on your primary device:

```bash
kubectl exec -n openclaw deployment/openclaw -c openclaw -- \
  node -e "
    const fs = require('fs');
    const cfg = JSON.parse(fs.readFileSync('/home/node/.openclaw/openclaw.json'));
    cfg.plugins = cfg.plugins || {};
    cfg.plugins.entries = cfg.plugins.entries || {};
    cfg.plugins.entries.signal = { enabled: true };
    fs.writeFileSync('/home/node/.openclaw/openclaw.json', JSON.stringify(cfg, null, 2));
    console.log('Signal plugin enabled');
  "
 
kubectl rollout restart deployment/openclaw -n openclaw
```
### 11.4 Link the Device

After the pod restarts, check the logs for a Signal linking URI or QR code:

```bash
kubectl logs -n openclaw deployment/openclaw -c openclaw --tail=30 | grep -i signal
```
On your primary Signal device, go to Settings → Linked Devices → Link New Device, and scan the QR code or follow the linking URI from the logs. Once linked, OpenClaw will respond to Signal messages sent to the dedicated number.


> **✅ CHECKPOINT: Signal connected**
> **Run:**
> kubectl logs -n openclaw deploy/openclaw -c openclaw --tail=20 | grep -i signal
> **Expected:**
> *Logs show Signal provider started and connected without errors*


## 12. Operational Notes

### 12.1 Persistent State

All OpenClaw configuration, conversation history, and installed skills are stored on the Longhorn PVC at /home/node/.openclaw. This data survives pod restarts and redeployments. The Longhorn volume is replicated across cluster nodes for redundancy.

### 12.2 Updating OpenClaw

The image is pinned (tag + digest), so a restart does **not** update it. Normally we follow **`extended-stable`**: a release
line from an earlier month that still gets security and reliability fixes, instead of the near-daily `latest`. The current
version is in `npm view openclaw dist-tags`; the `extended-stable` image tag can lag behind it, so use the numbered tag.
Since 2026-12-31 we are ahead of it on `2026.12.22`, because the fix for hidden follow-up turns that replaced final answers
(openclaw PR 209137, in 2026.12.6) is not in 2026.11.35. Go back to `extended-stable` once that line has moved past it.

1. Test the new image in a throwaway pod **without** the PVC or `openclaw-secrets`: entrypoint, and that
   `lock-recover.mjs` still understands `recover-lock --json` (9.8). Also start the gateway there once on a copy of
   `openclaw.json` with dummy secrets and Discord off: it shows retired settings. Delete the pod.
2. Copy `openclaw.json` to node1 (`~/openclaw-backups/`, 0600, contains secrets, never in this repo).
3. Scale to 0, wait for the pod to go, then take a Longhorn snapshot of `openclaw-data`.
4. Change tag and digest **in both containers** of `openclaw/deployment.yaml` and apply it.
5. Wait for `[discord] ... bot check resolved` in the log, then run `openclaw channels status`. Compare `openclaw.json`
   with the copy.
6. The plugins update and reload themselves a few minutes **after** the first start. When `openclaw plugins list` shows the
   new version, run `kubectl -n openclaw rollout restart deploy/openclaw` once (about 2 min offline): it frees the memory
   the upgrade used and proves that a normal restart works.

**To go back**, restore the snapshot together with the old image. The old image alone may refuse data that the new version
has migrated.

**2026-12-28, 2026.11.6 → 2026.11.35:** offline about 11 min (18:43 to 18:54 UTC), of which about 2 min was the image
download on a node that didn't have it. The Discord and Brave plugins updated themselves to 2026.11.35 at first start, and
`openclaw.json` was unchanged. Snapshot: `openclaw-data-pre-2026-11-35`.

**2026-12-31, 2026.11.35 → 2026.12.22:** offline about 6 min (06:07 to 06:13 UTC), plus a short restart for the plugins.
Snapshot: `openclaw-data-pre-2026-12-22`.

- The first start failed with `Client credential directory is unsafe` (exit 78, restart loop, no data changed). 2026.12
  refuses state that the group can write to, and `fsGroup` makes the volume group-writable on every mount. The
  `fix-permissions` init container now also runs `chmod -R go-rwx /data`. A test pod without the volume does not show this.
- Migrated by itself at start: `agents.defaults.compaction.mode` removed (retired), databases upgraded, the built-in
  "Dreaming" job removed (retired in 2026.12.21).
- New default: idle summaries of conversations above 150,000 tokens, which use the model in the background. To turn them
  off: `agents.defaults.compaction.idle: false`.
- Cleaned up afterwards: the old #general session archived (`openclaw sessions archive <key>`), the learned skill
  `web-research-fallback` archived (`openclaw gateway call skills.workshop.archive`), and the owner's Discord account set in
  `commands.ownerAllowFrom` (`discord:user:<id>`; the owner gets full operator rights from chat).

### 12.3 Viewing Logs

```bash
# Recent logs
kubectl logs -n openclaw deployment/openclaw -c openclaw --tail=30
 
# Follow logs in real time
kubectl logs -n openclaw deployment/openclaw -c openclaw -f
 
# Previous container logs (after a crash)
kubectl logs -n openclaw deployment/openclaw -c openclaw --previous
```
### 12.4 Web UI Access

OpenClaw’s gateway binds to localhost (127.0.0.1:18789) by default, which means the MetalLB LoadBalancer IP will not serve the web UI without additional configuration. For web UI access, use port-forwarding:

```bash
kubectl port-forward -n openclaw deployment/openclaw 18789:18789
```
Then open http://localhost:18789 in your browser and enter the gateway token found in the config:

```bash
kubectl exec -n openclaw deployment/openclaw -c openclaw -- \
  cat /home/node/.openclaw/openclaw.json | grep token
```
### 12.5 Configuration File

The OpenClaw configuration lives at /home/node/.openclaw/openclaw.json inside the container. To view or edit it:

```bash
# View current config
kubectl exec -n openclaw deployment/openclaw -c openclaw -- \
  cat /home/node/.openclaw/openclaw.json
```
### 12.6 Resource Usage

On the RK3588 ARM64 nodes, OpenClaw typically consumes 150–400m CPU at idle. On the 2026.9.x releases idle memory is about 1.1 GiB RSS (it was 400–800 Mi on early-2026 builds), and OpenClaw logs `memory pressure: level=warning` against its own 1 GiB threshold. Keep the 2Gi limit. During active conversations with tool use (web browsing, code execution), usage may spike to the 1000m/2Gi limits briefly. The 1.1 GB container image includes a Chromium browser for web automation.

## 13. Cleanup

To completely remove OpenClaw from your cluster:

```bash
# Delete all resources
kubectl delete -f openclaw-deploy.yaml
 
# Delete the secrets
kubectl delete secret openclaw-secrets -n openclaw
 
# Delete the namespace
kubectl delete namespace openclaw
 
# Verify everything is gone
kubectl get all -n openclaw
```
Note: Deleting the PVC will permanently destroy all OpenClaw state, conversation history, and configuration. Back up the data first if needed.

## 14. Quick Reference

|                           |                                                                                                |
|---------------------------|------------------------------------------------------------------------------------------------|
| **Task**                  | **Command**                                                                                    |
| **Check pod status**      | kubectl get pods -n openclaw                                                                   |
| **View logs**             | kubectl logs -n openclaw deploy/openclaw -c openclaw --tail=20                                 |
| **Restart pod**           | kubectl rollout restart deploy/openclaw -n openclaw                                            |
| **View config**           | kubectl exec -n openclaw deploy/openclaw -c openclaw -- cat /home/node/.openclaw/openclaw.json |
| **Check service IP**      | kubectl get svc -n openclaw                                                                    |
| **Port-forward web UI**   | kubectl port-forward -n openclaw deploy/openclaw 18789:18789                                   |
| **Check current model**   | kubectl logs -n openclaw deploy/openclaw -c openclaw \| grep model                             |
| **Check MetalLB pools**   | kubectl get ipaddresspool -A                                                                   |
| **Check Longhorn volume** | kubectl get pvc -n openclaw                                                                    |

## 15. Troubleshooting Summary

|                                         |                                                                      |                                                                                                 |
|-----------------------------------------|----------------------------------------------------------------------|-------------------------------------------------------------------------------------------------|
| **Symptom**                             | **Cause**                                                            | **Fix**                                                                                         |
| **EACCES permission denied**            | Longhorn PVC owned by root, container runs as UID 1000               | Ensure init container with chown -R 1000:1000 /data is present in deployment                    |
| **Discord error 4014, crash loop**      | Message Content Intent not enabled in Discord Developer Portal       | Enable all Privileged Gateway Intents, Save, then kubectl rollout restart                       |
| **Pod stuck at 0/1 Running**            | Liveness/readiness probes failing because gateway binds to localhost | Remove probes from deployment (probes are not needed for Discord-only access)                   |
| **LoadBalancer IP \<pending\>**         | MetalLB address-pool annotation does not match configured pool name  | Check pool name: kubectl get ipaddresspool -A, fix annotation to match                          |
| **Model too expensive**                 | Default is Claude Opus (higher per-token price than Sonnet)          | Follow Section 8 to switch to Sonnet; check current prices on Anthropic's pricing page           |
| **Bot not responding in Discord**       | Bot not invited to server, or lacks Send Messages permission         | Re-invite with correct OAuth2 permissions; check channel permissions                            |
| **Bot stops responding after restart**  | Config overwrite reset groupPolicy to allowlist                      | Check logs for Config overwrite line; re-run Section 8.1 to restore settings                     |
| **Model reverts to Opus after restart** | Config overwrite regenerated defaults                                | Re-apply Sonnet model per Section 8.1 (configMode no longer exists, see Section 8.3)             |
| **Web search not working**              | BRAVE_API_KEY not configured                                         | Add Brave API key per Section 10; verify with bot query                                         |
