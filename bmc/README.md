# Turing Pi BMC: firmware and the `tpi` tool

The BMC is the small management computer on the Turing Pi 2.5.1 board. It switches node power, flashes the nodes, gives
serial consoles and runs the onboard switch. Web page: `https://192.168.1.223`.

## Which project the software comes from

Both the firmware and `tpi` come from a **community fork**, not from Turing Pi:

| | Community fork (in use) | Turing Pi (upstream) |
|---|---|---|
| Firmware | [excavador-turing/BMC-Firmware](https://github.com/excavador-turing/BMC-Firmware) | [turing-machines/BMC-Firmware](https://github.com/turing-machines/BMC-Firmware), last release 2.1.0 (2025-02-05) |
| `tpi` | [excavador-turing/tpi](https://github.com/excavador-turing/tpi) | [turing-machines/tpi](https://github.com/turing-machines/tpi), last release 1.0.7 (2024-11-04) |
| Docs | [turingpi.xyz](https://turingpi.xyz/guides/) | [docs.turingpi.com](https://docs.turingpi.com/) |

The fork started in September 2026, has few maintainers and releases often. Its firmware controls power and disks for
every node, so read the changelog before each upgrade and don't install a release on the day it comes out. We have
checked checksums and package contents, not reviewed the source.

## Versions (2026-12-28)

| What | Version | Notes |
|---|---|---|
| BMC firmware | **2.72.0** since 2026-12-31 | was 2.69.0, kept on the board as the rollback version. One network cut of 18 s; the nodes kept running |
| `tpi` | **3.4.0** on all four nodes | from the fork; replaces 1.0.7 on node1 |

- By the fork's README, upstream `tpi` 1.0.7 **can't change anything** on this firmware (bmcd 2.49.0 and later refuse
  it). It can still read, for example `tpi info`.
- `tpi ssh-key` needs bmcd 2.56.0 and `tpi tls acme` needs 2.57.0. Firmware 2.72.0 has bmcd 2.61.0, so both should work
  (not tried yet).
- Firmware 2.59.0 and later accept TLS 1.3 only.

## Installing `tpi`

The nodes get it from Ansible (tag `tpi`, pinned version and checksum). By hand, on any arm64 Debian or Ubuntu machine:

```bash
R=https://github.com/excavador-turing/tpi
curl -fLO $R/releases/download/v3.4.0/tpi-3.4.0-aarch64-linux.deb
sha256sum tpi-3.4.0-aarch64-linux.deb
sudo dpkg -i tpi-3.4.0-aarch64-linux.deb
```

Expected SHA-256: `5531da4d2409d039e6409d9f39ec2b841cbb4cc9a4600e283a73f5c69bc765b2`. The fork has no apt repository, so
`apt upgrade` won't update it. The `tpi` packages on crates.io, the AUR and `firmware.turingpi.com` are upstream's.

To go back, install upstream's 1.0.7 package with `dpkg -i`.

## First connection: approve the certificate

Since 2.0.0 `tpi` checks the BMC's certificate, and the BMC's is self-signed. Do this once per user on each machine:

1. Run `tpi info --host 192.168.1.223`. It refuses and prints a SHA-256 fingerprint.
2. Compare it with the BMC web page, **Security → Certificates**. Don't trust the refusal message alone.
3. If they match:

```bash
tpi info --host 192.168.1.223 --pin <fingerprint>
```

The board's key is then remembered in `~/.cache/tpi/pins`. Don't use `--insecure`: it hands the password to whatever
answers.

`tpi` asks for the login. Scripts should use `--password-file` (mode 600) or `--password-stdin`, never `--password` or
`TPI_PASSWORD=…` on the command line. If the BMC still has the factory login, change it.

## A trusted certificate (since 2027-01-01)

The board now serves a Let's Encrypt certificate for `bmc.geekstyle.net`, so browsers and `tpi` accept
`https://bmc.geekstyle.net` without a pin. The steps above are only needed again after `tpi tls reset`.

How it fits together:

- **The name** is an OPNsense Unbound host override to the BMC's address. It doesn't exist in public DNS.
- **The certificate** is issued in the cluster, not by the board: `bmc-cert.yaml` (namespace `bmc-cert`, ClusterIssuer
  `letsencrypt-dns01`, DNS check through Cloudflare). The board can't do that check itself: its own `tpi tls acme` only
  speaks HTTP-01, which Let's Encrypt can't reach here.
- **Installing** means copying certificate and key to the board and running `tpi tls install` there. On the board `tpi`
  needs no password. It takes effect on the next connection, with no restart.

```bash
B="ssh root@bmc.geekstyle.net"
g(){ kubectl -n bmc-cert get secret bmc-geekstyle-net-tls \
  -o jsonpath="{.data.$1}" | base64 -d; }
$B 'umask 077; mkdir -p /tmp/le; cat > /tmp/le/cert.pem' < <(g 'tls\.crt')
$B 'umask 077; cat > /tmp/le/key.pem' < <(g 'tls\.key')
$B 'cd /tmp/le && tpi tls install --cert cert.pem --key key.pem;
    rm -rf /tmp/le; tpi tls show'
```

Things to know:

- **The board does not renew it.** cert-manager renews the secret about 30 days before the end (first time around
  2027-03-01; the certificate ends 2027-03-31). The install above then has to be repeated. Not automated yet.
- `tpi tls install` refuses a certificate when none of its names resolves to one of the board's addresses, as seen from the
  board. So the DNS override has to exist first.
- The certificate only names `bmc.geekstyle.net`. By address or as `turingpi.local` the board still gives a warning, and
  pins stored for the old self-signed certificate no longer match.
- The key stays the same across renewals (`rotationPolicy: Never`).
- `tpi tls reset` goes back to a self-signed certificate.
- On the nodes: `export TPI_HOSTNAME=bmc.geekstyle.net` (node1 has it in `~/.bashrc`).

## Monitoring (since 2026-12-28)

| File | What |
|---|---|
| `bmc-monitoring.yaml` | Prometheus scrape of `http://192.168.1.223:9110/metrics` (30 s) and four alerts |
| `grafana-dashboard-bmc.yaml` | The project's own Grafana dashboard, "Turing Pi 2 BMC", from release 2.69.0 |

Port 9110 is plain HTTP without a login, and serves only metrics. Alerts go to Discord:

| Alert | When |
|---|---|
| `BmcOverheating` | above 75 °C for 10 min (normal is about 50 °C) |
| `BmcPortDown` | an outside port, or the port of a powered-on node, has no link for 3 min |
| `BmcRestarted` | the BMC restarted in the last hour; expected during a firmware upgrade |
| `BmcMetricsDown` | no answer for 10 min, so the other three are blind |

`bmcd_node_power_on_seconds` restarts with the BMC, so it does not show how long a node has really been on.

## The BMC's address

The BMC is on **DHCP** again since 2026-12-31; OPNsense reserves `192.168.1.223` for it. From 2026-12-28 until then it had
the same address as a static one. On firmware **older than 2.71.1**, don't use DHCP
([BMC-Firmware#312](https://github.com/excavador-turing/BMC-Firmware/issues/312)). The bug, for the record:

- **Why:** on DHCP, `br0` asks for its address before the board's VLAN rules are set. For a few seconds both uplinks are
  in one flat bridge, so the DHCP server on VLAN 14 can answer first. The BMC then holds a `192.168.5.x` address on the
  house LAN and can't be reached until that lease ends (30 min).
- **What it did:** the first try at 2.69.0 (2026-12-28 06:08 UTC) couldn't reach its gateway within 60 s, so the BMC went
  back to 2.59.0, which then got the wrong address as well. With the static address the update passed first time (18:25 UTC).
- **Any restart** on DHCP can hit this, not only an update. If the BMC disappears after one, look for its MAC in the Kea
  leases for VLAN 14. Leave the board's power alone: the nodes keep running.

Changing the address (the new one must be confirmed, or the BMC puts the old one back):

```bash
tpi network address apply --host 192.168.1.223 \
  --static 192.168.1.223/24 \
  --gateway 192.168.1.1 --dns 192.168.1.1 \
  --window 300
tpi network address confirm --host 192.168.1.223 <token>
```

The default window is 30 s and 300 is the longest. For DHCP, use `--dhcp` in place of the address, gateway and DNS.

## Upgrading the firmware

**A BMC upgrade or reboot can cut the network to all four nodes for about 20 seconds**, because it resets the onboard
switch. Follow the checklist in [`network/README.md`](../network/README.md) ("BMC firmware upgrade / reboot checklist").
It took OpenClaw down for two days on 2026-11-19, and again on 2026-12-07.

1. Read the [changelog](https://github.com/excavador-turing/BMC-Firmware/blob/HEAD/CHANGELOG.md) from the running version
   to the new one.
2. Stage it. The BMC downloads the image and checks it; nothing restarts yet:
   ```bash
   tpi firmware install v2.69.0 --host 192.168.1.223
   ```
   The metric `bmcd_firmware_update_staged` turns to 1. `tpi firmware unstage` cancels it.
3. Do the checklist's "before" steps, then `tpi reboot --host 192.168.1.223`. This is the moment the network drops.
4. The new image runs on trial, and the BMC goes back to the old one by itself if its checks fail. Confirm the version
   with `tpi info`, then do the checklist's "after" steps and update the version table above. The checks and their results
   are in `/mnt/overlay/postupdate.log` on the BMC; a line with `FAILED` says why an image was refused.

## Back to DHCP

BMC-Firmware#312 is fixed since 2.71.1: the VLAN rules now run before the BMC asks for its address (`pre-up` instead of
`post-up` in `/etc/network/interfaces`, seen on our board with 2.72.0). A trial on 2026-12-31 got the right address from
DHCP within seconds. OPNsense reserves the BMC's address (Kea), so nothing else changes. If the router starts later than the BMC,
the BMC keeps asking. A lease **at boot** is not tested on our board yet.

Run `bmc/use-dhcp.sh` on node1. It applies DHCP on trial, checks and confirms; `tpi` asks for the BMC login. To go back:
`tpi network address apply --static <address>/24 --gateway <gw> --dns <gw> --window 300`, then confirm.

## A UPS on USB

Plug it into the board's **USB-A port**: on v2.5 boards that port belongs to node1 only. Ubuntu on node1 has the USB HID driver
and `nut-server`, so no BMC module is needed. The BMC itself has no HID driver, and its USB only reaches the nodes.
Not tested yet. NUT on node1 would call `runbooks/cluster-move/power-event.sh`.

Our UPS: GoldenMate 1000VA/800W (LiFePO4). There are two versions: the "Pro" one has a square USB-B port, the older one only a
round service connector that is no use here. NUT knows the Pro one (`usbhid-ups`, USB ID `06da:ffff` or `075d:0300`,
[NUT#3501](https://github.com/networkupstools/nut/issues/3501)). What to expect from Ubuntu's NUT 2.8.1:

- Mains/battery status and charge in percent work. The load isn't reported.
- **The remaining runtime is wrong** (599940 s in that report), and the "low battery" bit is only read correctly by a NUT
  newer than 2.8.5. So take the decision from "on battery" plus the charge and how fast it falls, not from those two.
