"""Export one person's 1:1 Signal chat with Mickey (default Hermes profile) as Markdown + JSON, read-only.

Run inside the gateway container (it reads $HERMES_HOME/state.db; Mickey's copy is not changed):
  kubectl -n hermes exec -i deploy/hermes -c gateway -- python3 - "Display Name" < export_dm.py
Writes /tmp/dm-export.md (for the person's vault) and /tmp/dm-export.json (for import_honcho.py), and prints only
counts and a secret scan (no message text), so the operator never reads the conversation.

Kept: user and assistant text. Left out: tool calls/results, Hermes' compaction summaries
(_compressed_summary = 1), failed or hidden turns. Group chats are never exported (other people's messages).
"""
import collections
import datetime
import json
import os
import re
import sqlite3
import sys

NAME = sys.argv[1]
FIRST = NAME.split()[0]
c = sqlite3.connect(os.environ["HERMES_HOME"] + "/state.db")
row = c.execute("select id from sessions where source='signal' and chat_type='dm' and display_name=?", (NAME,)).fetchone()
if not row:
    sys.exit(f"no Signal DM session for {NAME!r}")
rows = c.execute("""select role, content, timestamp from messages where session_id=? and role in ('user','assistant')
    and coalesce(_compressed_summary,0) = 0 and coalesce(display_kind,'') not in ('failed_turn','hidden')
    and trim(coalesce(content,'')) <> '' order by id""", (row[0],)).fetchall()
out = ["# Signal chat with Sorcerer Mickey", "",
       f"{FIRST}'s one-to-one Signal conversation with Mickey, copied here on {datetime.date.today()} at their request.",
       "Only the messages are included (no web searches or other tool output, no group chats). Mickey still has his own",
       "copy. Times are UTC.", ""]
day = None
n = collections.Counter()
msgs = []
for role, content, ts in rows:
    d = datetime.datetime.fromtimestamp(ts, datetime.timezone.utc)
    if d.date() != day:
        day = d.date()
        out += ["", f"## {day.isoformat()}", ""]
    who = FIRST if role == "user" else "Mickey"
    n[who] += 1
    out += [f"**{who}** ({d:%H:%M}):", "", content.strip(), ""]
    msgs.append({"who": "person" if role == "user" else "mickey", "ts": d.isoformat(), "content": content.strip()})
if not msgs:
    sys.exit("nothing to export")
text = "\n".join(out).rstrip() + "\n"
PATTERNS = {"anthropic": r"sk-ant-[\w-]{10,}", "openai-ish": r"\bsk-[A-Za-z0-9]{20,}", "gitlab": r"glpat-[\w-]{10,}",
            "github": r"\bgh[pousr]_[A-Za-z0-9]{20,}", "slack": r"xox[abpr]-[\w-]{10,}", "aws": r"AKIA[0-9A-Z]{16}",
            "pem": r"-----BEGIN [A-Z ]+-----", "jwt": r"eyJ[\w-]{15,}\.[\w-]{15,}\.",
            "password=": r"(?i)passw(or)?d\s*[:=]\s*\S+",
            "long-token-ish": r"\b(?=[A-Za-z0-9_\-]*\d)(?=[A-Za-z0-9_\-]*[A-Za-z])[A-Za-z0-9_\-]{40,}\b"}
print("messages:", dict(n), "days:", sum(1 for line in out if line.startswith("## ")), "chars:", len(text),
      "span:", msgs[0]["ts"][:10], "to", msgs[-1]["ts"][:10], "longest:", max(len(m["content"]) for m in msgs))
print("secret scan (must be all 0):", {k: len(re.findall(v, text)) for k, v in PATTERNS.items()})
open("/tmp/dm-export.md", "w").write(text)
json.dump(msgs, open("/tmp/dm-export.json", "w"))
