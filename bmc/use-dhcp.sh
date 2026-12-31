#!/bin/bash
# Put the Turing Pi BMC back on DHCP: apply on trial, check, confirm. Run it on node1; tpi asks for the BMC login.
# If anything fails, the BMC returns to its fixed address by itself after 5 minutes.
set -eu
H=${1:-192.168.1.223}
# Log in first, with the output visible: tpi prints its login prompt on stdout, so $(...) below would hide it.
echo "Now (tpi may ask for the BMC login):"
tpi --host "$H" network address show
OUT=$(timeout 40 tpi --json --host "$H" network address apply --dhcp --window 300) ||
  { echo "Could not apply DHCP (or tpi asked for the login again). Nothing is kept."; exit 1; }
TOKEN=$(grep -oE '"token": *"[^"]+"' <<<"$OUT" | cut -d'"' -f4)
[ -n "$TOKEN" ] || { echo "No token in tpi's answer. Not confirmed: the fixed address comes back within 5 minutes."; exit 1; }
echo "On DHCP for now. Checking that the BMC still answers at $H ..."
for i in $(seq 1 12); do sleep 5; ping -c1 -W2 "$H" >/dev/null && ok=1 && break; done
[ "${ok:-}" = 1 ] || { echo "No answer at $H. Not confirmed: the fixed address comes back within 5 minutes."; exit 1; }
tpi --host "$H" network address confirm "$TOKEN"
tpi --host "$H" network address show
