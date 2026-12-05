#!/bin/bash
# Put an Anthropic Console API key (sk-ant-api03-…) into Secret ai-services/litellm-secret as ANTHROPIC_API_KEY and
# restart LiteLLM. Make a key just for LiteLLM (console.anthropic.com → API keys) and give it a spend limit; don't
# reuse Honcho's or OpenClaw's. The key is read silently and passed on stdin: never in argv, chat or shell history.
# Usage (k3-node1, interactive terminal): ai-services/set-litellm-anthropic-key.sh
set -euo pipefail
[ -t 0 ] || { echo "needs an interactive terminal (ssh to k3-node1); the ! prefix in Claude Code has no keyboard input" >&2; exit 1; }
read -rsp "Anthropic API key for LiteLLM (sk-ant-api03-…): " KEY; echo
[[ $KEY =~ ^sk-ant-api03-[A-Za-z0-9_-]{20,}$ ]] || { echo "doesn't look like a Console API key (sk-ant-api03-…)"; exit 1; }

printf '%s' "$KEY" | python3 -c '
import sys, json, urllib.request, urllib.error
k = sys.stdin.read().strip()
r = urllib.request.Request("https://api.anthropic.com/v1/messages", data=json.dumps({"model": "claude-haiku-5-5",
    "max_tokens": 1, "messages": [{"role": "user", "content": "hi"}]}).encode(),
    headers={"x-api-key": k, "anthropic-version": "2023-06-01", "content-type": "application/json"})
try:
    urllib.request.urlopen(r, timeout=30); print("key works")
except urllib.error.HTTPError as e:
    sys.exit("key test failed: HTTP %d %s" % (e.code, e.read()[:200].decode("utf-8", "replace")))'

printf '%s' "$KEY" | python3 -c '
import sys, json, base64
print(json.dumps({"data": {"ANTHROPIC_API_KEY": base64.b64encode(sys.stdin.read().strip().encode()).decode()}}))' |
  kubectl -n ai-services patch secret litellm-secret --type merge --patch-file /dev/stdin
unset KEY
kubectl -n ai-services rollout restart deploy/litellm
kubectl -n ai-services rollout status deploy/litellm --timeout=180s
echo "done: LiteLLM has the key"
