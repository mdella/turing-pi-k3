#!/usr/bin/env bash
# Quiet inbox watcher: runs inbox.py every 10 minutes and prints NOTHING while the inbox is empty.
# It exits (which wakes the Claude Code session, once) only when
#   - there are new messages: prints them as JSON, exit 0
#   - the check failed 6 times in a row (about an hour): prints the last error, exit 1
# Start it as a background task; start it again after each exit. See watch-prompt.md.
CHECK=${INBOX_CMD:-$(dirname "$(readlink -f "$0")")/inbox.py}
EVERY=${INBOX_INTERVAL:-600} MAX_FAILS=6 fails=0
err=$(mktemp); trap 'rm -f "$err"' EXIT
while true; do
  if out=$(timeout 300 "$CHECK" 2>"$err") && [ -n "$out" ]; then
    fails=0
    [ "$out" = "[]" ] || { printf '%s\n' "$out"; exit 0; }
  else
    fails=$((fails + 1))
    if [ "$fails" -ge "$MAX_FAILS" ]; then
      echo "inbox check failed $fails times in a row; last error:"; tail -n 3 "$err"; exit 1
    fi
  fi
  sleep "$EVERY"
done
