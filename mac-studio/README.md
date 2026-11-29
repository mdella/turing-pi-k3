# Mac Studio — Local AI Host

The Mac Studio sits alongside the Turing Pi cluster as the lab's GPU box: it serves local LLMs and image generation that the RK1 nodes can't, reached from the cluster and the Raspberry Pi agent host over NetBird.

**Hardware:** M3 Ultra, 28-core CPU, 60-core GPU, 96 GB unified memory, macOS 26. Multi-user host, usually reached over SSH.

## Contents

| Section | What's there |
|---|---|
| [Benchmarks](benchmarks/README.md) | Local coding-model benchmarks — every `claude-local` round (qwen3.6, qwen3.8, qwen3-coder-next, Kimi distill, abliterated models), the scoring method, raw results and the harness |
| [FLUX.2 / ComfyUI / LLM servers](flux2/README.md) | ComfyUI + FLUX.2 setup, the `llama-server` and ComfyUI LaunchDaemon plists, the `ai-mem` memory hand-off script, the FLUX.2 MCP server |
| [Pi agent → Mac](../rpi-coder-cli/README.md) | Raspberry Pi coding agents (Goose, Aider, Claude Code) driving the Mac's `llama-server` |
| [Remote desktop](#remote-desktop-screen-sharing) | Screen Sharing from a laptop, tunnelled through k3-node1 |

## Services

| Port | Service | Notes |
|---|---|---|
| 11434 | Ollama | On-demand models, `/api`, OpenAI and Anthropic `/v1/messages` APIs. `MAX_LOADED_MODELS=1`, 32 K default context (`OLLAMA_CONTEXT_LENGTH=32768` since 2026-09-22), `NUM_PARALLEL=4` (`qwen3next` models forced to 1 slot), KV cache q8_0. |
| 8080 | llama.cpp `llama-server` | `qwen3-coder-next` (80B-A3B, Q4_K_M, ~49 GB loaded), launchd daemon `com.cstone.llama-server`; sleeps after 5 idle min (`--sleep-idle-seconds 300`, ~0.2 GB) and reloads on the next request; 4 slots × 64 K context, tool calls supported. |
| 8188 | Caddy → ComfyUI :8189 | Password-protected front for the local ComfyUI (Krea 2, FLUX.1/2, Qwen-Image, Chroma). |
| 8199 | ComfyUI (headless, `com.cstone.comfyui`) | Second ComfyUI instance (FLUX.2) using the Comfy Desktop venv and shared model store; Comfy Desktop.app must be quit so it doesn't hold 8199. See [flux2](flux2/README.md). |

**Memory is the constraint.** `llama-server` holds ~49 GB while awake, so any Ollama model over ~40 GB won't fit next to it; `ai-mem big` / `ai-mem coder` hands the memory back and forth. No LLM endpoint has authentication — trusted network only.

## Remote desktop (Screen Sharing)

macOS Screen Sharing is on (port 5900, Apple's own login). It is limited to the members of `com.apple.access_screensharing`: `toucan` and `mdella` (added 2026-11-28 with `sudo dseditgroup -o edit -a mdella -t user com.apple.access_screensharing`).

A laptop can't reach the Mac directly, so tunnel through **k3-node1**. From node1 the Mac answers on its NetBird address `100.101.193.15` (5900 and 22); its LAN address `192.168.4.248` gives "No route to host" there. On the laptop, either:

```bash
# A: forward through node1 only (node1 → Mac leg is NetBird/WireGuard)
ssh -N -L 5901:100.101.193.15:5900 <you>@k3-node1

# B: jump through node1 to sshd on the Mac (SSH end to end)
ssh -N -J <you>@k3-node1 -L 5901:localhost:5900 mdella@100.101.193.15
```

or keep B in `~/.ssh/config` and run `ssh -N mac-studio`:

```
Host mac-studio
    HostName 100.101.193.15
    User mdella
    ProxyJump <you>@k3-node1
    LocalForward 5901 localhost:5900
```

Then open `vnc://localhost:5901` (Finder ⌘K or the Screen Sharing app) and log in with the Mac account. Use a local port other than 5900: the Screen Sharing app refuses to connect to port 5900 on the laptop itself. jax is logged in at the console, so choose **log in as yourself** to get a separate session rather than sharing jax's screen. Non-Mac clients need a viewer that supports Apple's login (RealVNC Viewer, TigerVNC); the plain VNC-password option is off.

## Image-generation notes

- **fp8 UNets don't run on Apple Silicon** (`Undefined type Float8_e4m3fn` — MPS has no fp8 conversion). Use bf16 or GGUF weights for the diffusion model; fp8 *text encoders* are fine.
- Working stacks: Krea 2 Turbo bf16, FLUX.1-Krea-dev Q8_0 GGUF, Qwen-Image-2512 Q8_0 GGUF (+ 4-step Lightning LoRA), Qwen-Image-Edit-2511 Q8_0 GGUF.
