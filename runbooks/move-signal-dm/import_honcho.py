"""Replay /tmp/dm-export.json (from export_dm.py) into an agent's Honcho workspace, so it remembers the chat.

Run inside the gateway container:
  kubectl -n hermes exec -i deploy/hermes -c gateway -- python3 - <profile> < import_honcho.py
Uses the profile's own honcho.json (workspace-scoped key; workspace and the person's peerName come from it).
Session `imported-mickey-signal`: the person's messages under their peer (observed), Mickey's under peer `mickey`
with observe_me false (context only; Honcho builds no profile of Mickey). Original timestamps kept. Refuses to run
twice. Undo: delete that session in Honcho (the person's derived conclusions may need deleting too).
"""
import json
import os
import sys
import urllib.error
import urllib.request

PROFILE = sys.argv[1]
cfg = json.load(open(f"{os.environ['HERMES_HOME']}/profiles/{PROFILE}/honcho.json"))
KEY, BASE, WS, PERSON = cfg["apiKey"], cfg["baseUrl"].rstrip("/"), cfg["workspace"], cfg["peerName"]
SID = "imported-mickey-signal"


def req(method, path, body=None):
    r = urllib.request.Request(BASE + path, method=method, data=json.dumps(body).encode() if body is not None else None,
                               headers={"Authorization": "Bearer " + KEY, "Content-Type": "application/json"})
    try:
        raw = urllib.request.urlopen(r, timeout=120).read()
        return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        sys.exit(f"{method} {path}: HTTP {e.code} {e.read()[:300].decode()}")


req("POST", f"/v3/workspaces/{WS}/peers", {"id": PERSON})
req("POST", f"/v3/workspaces/{WS}/peers", {"id": "mickey", "configuration": {"observe_me": False}})
req("POST", f"/v3/workspaces/{WS}/sessions", {
    "id": SID, "metadata": {"source": "Mickey (default profile), Signal DM", "consent": "person agreed"},
    "peers": {PERSON: {"observe_me": True, "observe_others": False},
              "mickey": {"observe_me": False, "observe_others": False}}})
existing = req("POST", f"/v3/workspaces/{WS}/sessions/{SID}/messages/list", {})
if existing.get("total", len(existing.get("items", []))):
    sys.exit("session already has messages; not importing twice")
msgs = json.load(open("/tmp/dm-export.json"))
done = 0
for i in range(0, len(msgs), 100):  # Honcho: max 100 messages per request, 25k chars each
    batch = [{"peer_id": PERSON if m["who"] == "person" else "mickey", "content": m["content"], "created_at": m["ts"],
              "metadata": {"source": "mickey-signal"}} for m in msgs[i:i + 100]]
    done += len(req("POST", f"/v3/workspaces/{WS}/sessions/{SID}/messages", {"messages": batch}))
print(f"imported {done} of {len(msgs)} into {WS}/{SID}; deriver queue: "
      f"GET /v3/workspaces/{WS}/queue/status?session_id={SID}")
