# External SSD for model storage: blocked by macOS privacy controls (2026-11-02)

## What we tried

A Samsung 990 PRO 2 TB was attached over Thunderbolt/USB4 and appears as `/Volumes/ExtSSD01` (APFS, external).
The aim was to move the large model stores off the internal disk and keep their paths unchanged with symlinks, so no config would need rewriting:

| Store | Size | Used by |
|---|---|---|
| `/Users/Shared/ollama/models` | 323 GB | Ollama, LaunchDaemon `com.ollama.serve`, runs as `jax` |
| `/Users/Shared/comfyui/models` | 264 GB | ComfyUI, `com.mdella.comfyui` daemon plus jax's headless ComfyUI |
| `/Users/Shared/models` | 70 GB | openbiollm-70b GGUF source |
| `/Users/Shared/llama-models` | 45 GB | llama-server, LaunchDaemon `com.cstone.llama-server`, runs as `jax` |
| `~/.omlx/cache` | 40 GB | oMLX SSD KV cache |

The copies themselves went fine: about 740 GB in 6 minutes using `sudo ditto`, verified identical by path, size and mtime.
The swap was tried on Ollama only. Steps:

1. Stopped the daemon.
2. Moved `models` aside.
3. Created `models -> /Volumes/ExtSSD01/Shared/ollama/models`.
4. Restarted the daemon.

## What happened

Ollama started and logged its config, then **hung for good**: 0 % CPU, port 11434 open but not answering.
`sample` showed the main thread blocked in `open()`.
The `tccd` log shows why:

```
tccd: AUTHREQ_PROMPTING: service=kTCCServiceSystemPolicyRemovableVolumes,
      subject=/opt/homebrew/Cellar/ollama/0.34.3/libexec/ollama (identifier=a.out, euid=502)
```

macOS's privacy system (TCC) asks the user before any app reads a **removable/external volume**.
For a LaunchDaemon there is nobody to answer.
The question goes to whoever is at the console (jax's session, normally unattended), and the daemon's `open()` waits indefinitely.
It doesn't fail, so this is a **silent outage**: the service looks up but never responds.

Ollama was put back on the internal disk.
It was down about 3 minutes, and all 11 models were listed again afterwards.
The copies on the SSD were deleted.

Interactive SSH shells are not affected.
mdella's shell, `ditto` and `ls` all read and wrote the drive without a prompt, because sshd is the responsible process and Remote Login has disk access.
That is why the copy succeeded and only the daemon failed.

## Why there is no easy workaround

| Idea | Why it doesn't work here |
|---|---|
| Click **Allow** / add the binary under System Settings → Privacy & Security → Full Disk Access | Needs a GUI session on the console (jax's), e.g. via Screen Sharing; TCC can't be granted from the CLI. The grant also keys on the binary's identity, and the Homebrew Ollama is ad-hoc signed (`identifier=a.out`), so TCC pins it to the versioned Cellar path `/opt/homebrew/Cellar/ollama/0.34.3/...`. **Every `brew upgrade` changes that path, and the service silently hangs again** until someone clicks Allow. The same applies to `llama-server` (Homebrew) and the ComfyUI/oMLX venv Pythons (uv-managed, path changes when the Python is upgraded). |
| Edit the TCC database directly | `/Library/Application Support/com.apple.TCC/TCC.db` is protected by SIP. `tccutil` can only *reset* permissions, not grant them. Disabling SIP on a shared, internet-facing host isn't acceptable. |
| Path tricks: symlink, firmlink, bind/`nullfs` mount, mounting the volume outside `/Volumes` | TCC decides by the *volume* being accessed (an external device), not the path used to reach it. The symlink is exactly what we tried. A different mount point is expected to behave the same, but this was not tested. |
| Run the daemons as root | Root is not exempt from TCC privacy checks. It would also break the shared-host model, where Ollama and llama-server belong to `jax`. |
| Give Full Disk Access to a wrapper (e.g. `/bin/bash`) and start the daemon through it | Still needs the GUI to grant it. Granting a shell FDA hands every script run by that shell full disk access, a much bigger hole than the problem it solves. |
| Pre-approve via a PPPC configuration profile | This is Apple's supported way to grant TCC to headless services, but PPPC payloads are honoured **only from an MDM**. User-installed profiles can't grant them, and this Mac isn't MDM-enrolled. |
| Make the drive look internal | TCC and the OS classify it by its bus (Thunderbolt/USB, external). There's no supported switch. |

Even with a grant, there is a second risk: at boot the daemons can start before the external volume mounts.
`AutomountDisksWithoutUserLogin` (set, see below) lets the drive mount without a login, but nothing orders the daemons after it.
To be safe, each plist would need a wait-for-volume wrapper.

## What the drive can still be used for

- Anything run **from an SSH session** (as mdella or jax): cold model archives, downloads, build trees, and benchmark artifacts.
- Possibly the oMLX cache, because oMLX is started by hand from SSH (`start-omlx.sh`), not by launchd. This hasn't been tested and would need a restart from SSH to confirm.
- Backups or offloading of models we have ruled out, to be copied back when needed.

## Drive settings left in place

- `diskutil enableOwnership /Volumes/ExtSSD01`. It arrived with "Owners: Disabled", which makes every file writable by every user, including the `gitlab-ci` runner user.
- `AutomountDisksWithoutUserLogin = 1` in `/Library/Preferences/SystemConfiguration/autodiskmount`, so the drive mounts at boot on this headless host.
- Spotlight indexing off (`mdutil -i off`).
- The volume is **not encrypted**.
