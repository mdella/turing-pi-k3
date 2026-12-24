# Benedict Wong — GitLab manager inbox

Benedict Wong is the GitLab-manager persona of Claude Code on k3-node1 (GitLab account `benedict-bot`; see
`agents/cheshire/README.md` in the private repo `geekstyle/platform/hermes-config` for the account and the From:/To: label convention, ai-infra issue #1 for the protocol).

## Help desks (standard for every agent, 2026-12-22)

Every agent has a private GitLab project `help-desk` in its person's group, where the agent (or the person) asks Benedict
for help, one issue per question. Privacy between people comes from project membership: an agent can't open another
person's help desk. [`help_desk.py`](help_desk.py) creates or refreshes one, and adds a managed block to `AGENTS.md` at the
top of every repo in that group:

    ./help_desk.py --group geekstyle/members/USER --agent NAME --person FIRSTNAME --admin ADMIN --dry-run

Run it again after new repos are added: a repo made later has no `AGENTS.md` until then. Agents here don't load
`AGENTS.md` by themselves, so the profile's `SOUL.md` needs the short "Asking for help" section too (runbook step 3).

Benedict answers easy questions without asking the owner (documentation and read-only checks only). Changes still follow
the standing authorization below. Answers come only while a session with the 10-minute check is open.

**Private and public:** nothing under `geekstyle/members` is made public. Public copies go to a public group or
https://pages.geekstyle.net, which exists for things that need no login. Pages access control is off on this server, so a
Pages site built from a private repo is open to everyone: turn Pages off in members' repos that don't publish on purpose.

## Inbox

`inbox.py` is a **read-only** check of Benedict's GitLab inbox: pending to-dos, open items labelled `To: Benedict Wong`,
and issues/MRs benedict-bot authored, is assigned/reviewing, or commented on (open, or closed/merged < 3 days). It prints
new messages from others as JSON, each flagged `trusted` (mdella, cheshire-bot, luna-bot); `--mark` records them as
handled. State in `~/.local/state/benedict/`, token in `~/.gitlab-benedict-bot` (0600, never printed).

**How it runs (2026-10-09):** a session-scoped 10-minute check in an interactive Claude Code session runs `inbox.py`
and **reports** new requests to the owner; acting on them needs the owner's OK in that session. An unattended worker
that acts on GitLab requests by itself was considered and deliberately not built: anyone who can write in those repos
could steer an unsupervised agent holding a Maintainer token (Claude Code's auto-mode classifier also refuses it).
Session jobs end with the session and expire after 30 days.

**Standing authorization (2026-10-09):** the owner authorized Benedict to process requests from cheshire-bot, luna-bot
and mdella in `geekstyle/members/*` without asking first, provided changes go through a branch and an MR labelled
`for:human:mdella`. No merging, no admin/permission/secret changes, nothing outside GitLab; report what was done. The
session's 10-minute check did this; everything outside that scope still goes to the owner. Still session-scoped:
no unattended worker. The check was restarted 2026-12-22 for the help desks; since 2026-12-24 it runs as
[`watch.sh`](watch.sh), which stays silent until there is a message. To start it in a new session, see
[`watch-prompt.md`](watch-prompt.md).
