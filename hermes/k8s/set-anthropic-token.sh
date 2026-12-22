#!/bin/bash
# Put an Anthropic setup token (sk-ant-oat01-…, from `claude setup-token`) into ONE Hermes profile's .env — for an
# agent with its own token (e.g. Baltar). For the token Mickey, Cheshire, Luna and Glitchy share, use reauth-anthropic.sh.
# The token is read silently and passed on stdin — never in argv, chat or shell history. No gateway restart.
# Usage (k3-node1, interactive terminal): hermes/k8s/set-anthropic-token.sh <profile>
set -euo pipefail
P=${1:?usage: $0 <profile>}
[[ $P =~ ^[a-z0-9]+$ ]] || { echo "bad profile name"; exit 1; }
G="kubectl -n hermes exec -i deploy/hermes -c gateway --"
[ -t 0 ] || { echo "needs an interactive terminal (ssh to k3-node1); the ! prefix in Claude Code has no keyboard input" >&2; exit 1; }
$G test -f "/home/ubuntu/.hermes/profiles/$P/.env" || { echo "profile $P has no .env"; exit 1; }
read -rsp "Anthropic setup token for profile $P (sk-ant-oat01-…): " TOKEN; echo
[[ $TOKEN =~ ^sk-ant-oat01-[A-Za-z0-9_-]{20,}$ ]] || { echo "doesn't look like a setup token (sk-ant-oat01-…)"; exit 1; }

printf '%s' "$TOKEN" | $G python3 -c '
import sys, json, urllib.request, urllib.error
t = sys.stdin.read().strip()
r = urllib.request.Request("https://api.anthropic.com/v1/messages", data=json.dumps({"model": "claude-haiku-5-5",
    "max_tokens": 1, "messages": [{"role": "user", "content": "hi"}]}).encode(), headers={"Authorization": "Bearer " + t,
    "anthropic-version": "2023-06-01", "anthropic-beta": "oauth-2025-04-20", "content-type": "application/json"})
try:
    urllib.request.urlopen(r, timeout=30); print("token works")
except urllib.error.HTTPError as e:
    msg = "HTTP %d %s" % (e.code, e.read()[:200].decode("utf-8", "replace"))
    if e.code == 401: sys.exit("token rejected: " + msg)
    print("token accepted, but the test call failed (continuing): " + msg)'

printf '%s' "$TOKEN" | $G python3 -c '
import os, re, sys, stat, tempfile
t = sys.stdin.read().strip(); f = os.environ["HERMES_HOME"] + "/profiles/" + sys.argv[1] + "/.env"
s = open(f).read()
n, k = re.subn(r"(?m)^ANTHROPIC_API_KEY=.*$", lambda _: "ANTHROPIC_API_KEY=" + t, s)
if k == 0: n, k = s.rstrip("\n") + "\nANTHROPIC_API_KEY=" + t + "\n", 1
if k != 1: sys.exit("%s: expected one ANTHROPIC_API_KEY= line, found %d" % (f, k))
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(f)); os.write(fd, n.encode()); os.close(fd)
os.chmod(tmp, stat.S_IMODE(os.stat(f).st_mode)); os.replace(tmp, f); print("updated ~/.hermes/profiles/%s/.env" % sys.argv[1])' "$P"
unset TOKEN
