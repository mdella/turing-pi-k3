# Runbook: a new standalone Hermes agent (Luna pattern)

Worked example: [Baltar](../baltar/README.md) (2026-12-03/04). Replace `NAME` (lowercase, the profile name and
`NAME.geekstyle.net`), `PERSON` (main user's Google address) and `USER` (their GitLab username).

Decisions to get from the owner first: name, who uses it (person + owner?), which extras (sandbox, cron, own GitLab
bot, publishing, S3, browser), and own Anthropic token or a shared one. Owner OKs: GitLab bot account and its access,
DNS record, Cloudflare Access app.

## 1. The person's accounts
1. **Zitadel:** `POST /v2/users/human` (username + email = PERSON, `isVerified: true`, no password). Their first Google
   sign-in auto-links by email. Grant project `scm` role `user` for GitLab.
2. **GitLab** (`gitlab-rails runner`, no admin PAT exists): `Users::CreateService` with `skip_confirmation`,
   `provider: "openid_connect"`, `extern_uid: <zitadel user id>`, and **`organization_id`** (GitLab 19 refuses without
   it: "Namespace organization can't be blank"). Private group `geekstyle/members/USER`, the person as Owner.

## 2. Hermes profile
```bash
kubectl -n hermes exec deploy/hermes -c gateway -- hermes profile create NAME --clone-from luna --no-alias --description "…"
```
> **Warning — clean the clone immediately.** `--clone-from` copies the source's `.env` (Anthropic key, bot tokens,
> publish token), `honcho.json` **including its Honcho key and workspace**, and **`memories/USER.md` + `MEMORY.md`**
> (what the source agent knows about its people). The running multiplexed gateway serves the new profile at once
> (no restart). Strip the secrets, empty both memory files, set `honcho.json` workspace/aiPeer/peerName, and replace
> `SOUL.md`. A new profile has no `API_SERVER_KEY`, so it's unreachable until you add one.

3. **`config.yaml`** (ruamel round-trip keeps the comments): `platform_toolsets.api_server` / `.cron`,
   `agent.disabled_toolsets` (the hard cap — cron jobs can widen their own toolsets otherwise), `mcp_servers`
   (token env names, render/repos paths, repos `allowed_prefixes`), and the terminal section (sandbox or none).
4. **Honcho:** `scripts/generate_jwt.py --workspace NAME --print-only` in `honcho-api`, piped straight into
   `honcho.json` `apiKey`; create the workspace with `POST /v3/workspaces {"id": "NAME"}`.
5. **Anthropic:** the owner runs `hermes/k8s/set-anthropic-token.sh NAME` on k3-node1 (hidden prompt; checks the token).
6. **`API_SERVER_KEY`:** random, in `profiles/NAME/.env` and Secret `NAME/NAME-hermes-api`. Check isolation from the
   gateway container: own key → `/p/NAME/v1/models` 200, other profiles' keys 401.

## 3. GitLab bot and publishing (if chosen)
- `NAME-bot` user (`projects_limit: 0`, `can_create_group: false`), Maintainer of `geekstyle/members/USER` only, PATs
  scope `mcp` (GitLab MCP) and `api` (repo_files tool), 1 year.
- Public group `NAME` + project `NAME/docs` (Pages public) seeded from `NAME/publish/site/`; project access token
  (Maintainer, api) → Secret `NAME-publish` (`GITLAB_TOKEN`, `MCP_TOKEN`); `kubectl apply -k NAME/publish`.
- Deliver tokens by piping the runner's output straight into the `.env` and Secrets; never print them.

## 4. Front end
- Copy `luna/luna.yaml` and `luna/publish/` to `NAME/` and rename (note `sed` with `*` skips `.gitlab-ci.yml`).
- Add the `NAME-webui` pods to the `hermes-gateway` NetworkPolicy (`hermes/k8s/network.yaml`).
- Zitadel project `NAME` (role check + project check on), role `user`, apps "NAME (Open WebUI)" (code, basic,
  redirect `https://NAME.geekstyle.net/oauth/oidc/callback`) and "Cloudflare Access (NAME)" (code, POST, redirect
  `https://geekstyle-007.cloudflareaccess.com/cdn-cgi/access/callback`); grant owner + person. Secret `NAME-webui-oidc`.
- `kubectl apply -f NAME/NAME.yaml`; check the bridge `/v1/models`.
- **The first Open WebUI login becomes admin: the owner signs in first.** Then copy Luna's settings rows
  (`openai.api_configs`, `direct.*`, `evaluation.arena.*`, `user.permissions`) into the new `webui.db` and restart.

## 5. Cloudflare (in this order, so the host is never public without Access)
IdP "Zitadel (NAME)" (oidc, PKCE, claims `urn:zitadel:iam:org:project:roles`) → Access app (self-hosted, 168h, that IdP
only, auto-redirect, allow policy with the emails) → tunnel rule before the 404 catch-all → proxied CNAME to
`<tunnel-id>.cfargotunnel.com`. Check: `https://NAME.geekstyle.net/` → 302 to cloudflareaccess.com.

## 6. Finish
Real reply through the site, docs (`NAME/README.md`, cloudflare/README, cluster notes), memory.
