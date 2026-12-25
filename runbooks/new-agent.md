# Runbook: a new standalone Hermes agent (Luna pattern)

Worked example: Baltar (2026-12-03/04; its folder is `agents/baltar/` in the private repo `geekstyle/platform/hermes-config`). Replace `NAME` (lowercase, the profile name and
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
Cleaner, used for Glitchy (2026-12-22): `hermes profile create NAME --no-alias --no-credentials --description "…"` makes a
profile without anyone's secrets or memories. Then copy in only an existing profile's `config.yaml` with the names changed,
and write a new `SOUL.md`, `.env` and `honcho.json`. The CLI says logins are "shared with the default profile", but the
gateway answers "No Anthropic credentials found" until the profile's own `.env` has a key (step 5).

> **Warning — if you clone, clean the clone immediately.** `--clone-from` copies the source's `.env` (Anthropic key, bot tokens,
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
- **Help desk (standard, 2026-12-22):** `benedict/help_desk.py --group geekstyle/members/USER --agent NAME ...` creates
  the private `help-desk` project and adds `AGENTS.md` to the group's repos. Add the "Asking for help" section to
  `SOUL.md` (copy it from another profile in hermes-config). Test: the agent quotes the help desk README's heading.
- Scheduled jobs that save files need `mcp-repos` in the profile's `cron` toolset. A tool that publishes goes in
  `api_server` only, with its own token, so scheduled jobs can't publish. Turn Pages off in the person's private repos.

## 4. Front end
- In hermes-config, copy `agents/luna/luna.yaml` and `agents/luna/publish/` to `agents/NAME/` and rename (note `sed` with `*` skips `.gitlab-ci.yml`).
- Add the `NAME-webui` pods to the `hermes-gateway` NetworkPolicy (`hermes/k8s/network.yaml`).
- Zitadel project `NAME` (role check + project check on), role `user`, apps "NAME (Open WebUI)" (code, basic,
  redirect `https://NAME.geekstyle.net/oauth/oidc/callback`) and "Cloudflare Access (NAME)" (code, POST, redirect
  `https://geekstyle-007.cloudflareaccess.com/cdn-cgi/access/callback`); grant owner + person. Secret `NAME-webui-oidc`.
- `kubectl apply -f NAME/NAME.yaml`; check the bridge `/v1/models`.
- Set `CORS_ALLOW_ORIGIN` to the instance's own `https://` address. The default `*` lets a page on any sibling subdomain read chats.
- **The first Open WebUI login becomes admin: the owner signs in first.** Before or after that (0.14.0 fills the `config`
  table at first start), copy Luna's settings rows
  (`openai.api_configs`, `direct.*`, `evaluation.arena.*`, `user.permissions`) into the new `webui.db` and restart.
- **Background tasks:** also copy the LiteLLM task connection (`openai.api_base_urls`, `openai.api_keys`,
  `openai.api_configs` entry with prefix `tasks`), `system_model.external = tasks.claude-haiku-5-5` (called `task.model.external` before Open WebUI 0.14.0) and the hidden model
  row, or titles and follow-ups go through Hermes into Honcho (see `agents/cheshire/README.md` in hermes-config, 2026-12-05).

## 5. Cloudflare (in this order, so the host is never public without Access)
IdP "Zitadel (NAME)" (oidc, PKCE, claims `urn:zitadel:iam:org:project:roles`) → Access app (self-hosted, 168h, that IdP
only, auto-redirect, allow policy with the emails) → tunnel rule before the 404 catch-all → proxied CNAME to
`<tunnel-id>.cfargotunnel.com`. Check: `https://NAME.geekstyle.net/` → 302 to cloudflareaccess.com.
Don't look the name up before the record exists: resolvers cache the "no such name" answer. `bin/cf` takes the body as an
argument, so send the IdP (it holds a client secret) from a script instead.

## 6. Optional: presentations (deck-harness)
Worked example: Baltar (2026-12-04). Works without a sandbox: GitLab CI builds the decks.
1. **Access (owner OK):** `USER` and `NAME-bot` Reporter on `deck-harness` (project 11) and `deck-template` (12),
   project-level only (the rest of `members/cheshire/presentations` stays private). Add `geekstyle/members/USER` to
   deck-harness's CI/CD job token **groups** allowlist (`POST /projects/11/job_token_scope/groups_allowlist`), or its
   pipelines can't pull the harness image.
2. **Tools:** in the profile's `mcp_servers.repos.env` set
   `REPO_FILES_DECK_TEMPLATE: "geekstyle/members/cheshire/presentations/deck-template"`. That adds `repo_create_deck`
   (copies the template, CI file included, so the agent never writes CI; the title goes on branch `draft`, `main`
   keeps the template) and `repo_deck_check` (pipeline state, layout report, failed-job log tail, up to 8 slide
   thumbnails as images). The MCP server restarts only with the gateway (ledger check first).
3. **Skill:** the reference copy is in deck-harness `docs/agent-skill/SKILL.md` (placeholders `<PERSON>`, `<GROUP>`;
   Baltar's live copy: `agents/baltar/skills/lecture-decks/SKILL.md` in hermes-config). Put it in
   `profiles/NAME/skills/productivity/lecture-decks/SKILL.md` with the names filled in. Baltar's person has an example deck,
   `presentations/test-deck` in their group (kept on purpose).
4. **Theme:** new decks are `theme: stock` (harness v2.0.0+). `geekstyle` is the owner's look; only on request.
5. **Publishing:** merging a deck to `main` publishes the site and PDFs publicly (Pages access control is off
   instance-wide). The skill has the agent draft on a branch and the person merge an MR.
6. **Check:** have the agent create a test deck, then `repo_deck_check` on `draft` must show a green layout check
   and slide images.

## 7. Optional: Obsidian vault without a sandbox
Worked example: Baltar (2026-12-04). Cheshire's and Luna's vaults are mounted in their
sandboxes (`vault-sync` sidecar); an agent without a sandbox uses the repo tools on the repo directly instead.
1. Create the private repo `geekstyle/members/USER/vault` as `NAME-bot` (no new access needed: the bot is already
   Maintainer of the group). Seed it with `agents/baltar/vault/README.md` from hermes-config (the person's
   phone setup), a `.gitignore` (`.obsidian/workspace*.json`, `.obsidian/plugins/obsidian-git/data.json`,
   `.trash/`) and a `NAME/` folder for the agent's own notes.
2. **No Git LFS** in this vault: the phone Git clients (Obsidian Git plugin on mobile = isomorphic-git, GitSync)
   don't support it. The README asks for JPG/PNG and small files.
3. Add a "notes vault" section to `SOUL.md`: private to the person, the agent writes in its own folder, other notes
   only on request (see `agents/baltar/SOUL.md` in hermes-config).
4. The person makes their own PAT (`read_repository` + `write_repository`); never in chat. Checked 2026-12-04:
   phone-style clients reach scm's git-over-HTTPS through Cloudflare (401 = asks for login, no 1010 block).

## 8. Optional: bring the person's Mickey (Signal) history along
Worked example: Baltar (2026-12-04, with the person's agreement; Mickey's copy kept). Only the person's **1:1 DM** with
Mickey: group chats mix other people's messages, so they never move. Get the person's consent first. The operator
doesn't read the chat: the scripts print counts and a secret scan only.
1. Export (read-only on Mickey's `state.db`):
   `kubectl -n hermes exec -i deploy/hermes -c gateway -- python3 - "Display Name" < runbooks/move-signal-dm/export_dm.py`
   Check the secret scan is all 0. Left out: tool output, Hermes' compaction summaries, failed/hidden turns.
2. Transcript to the vault: commit `/tmp/dm-export.md` as `NAME/From Mickey/Signal chat with Mickey.md` with the
   bot's token (from the profile's `.env`, inside the pod; never printed).
3. Memory: `kubectl -n hermes exec -i deploy/hermes -c gateway -- python3 - NAME < runbooks/move-signal-dm/import_honcho.py`
   (session `imported-mickey-signal`, person observed, Mickey's replies under peer `mickey` with `observe_me: false`).
   Then watch `GET /v3/workspaces/NAME/queue/status?session_id=imported-mickey-signal` until pending is 0.
4. Delete `/tmp/dm-export.*` from the pod. Nothing in Mickey changes.

## 9. Finish
Real reply through the site, docs (`NAME/README.md`, cloudflare/README, cluster notes), memory.
Owner CLI to the profile: `kubectl -n hermes exec -it deploy/hermes -c gateway -- hermes -p NAME chat`. Hermes 0.23
needs `~/.hermes/gateway.sock` at 0600; if it says "unsafe_control_permissions", see hermes/README Gotchas.
