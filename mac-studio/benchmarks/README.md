# Local Coding-Model Benchmarks — Mac Studio

Which local model can actually drive a coding agent on the Mac Studio (M3 Ultra, 96 GB unified)? Every round below gives Claude Code, pointed at a local model through `claude-local` (Claude Code → Ollama `/v1/messages`), the same autonomous build task and then checks what it produced.

**Current answer:** **`qwen4:35b-a3b-nvfp4` is the `claude-local` default since 2026-12-29** (round 12: 6 of 6 builds clean across Ollama and oMLX, ~4–6 min each). `qwen3.6:27b`, the default until then, has the longest record (1 defective build in 11 scored runs on Ollama, 0 in 3 on oMLX) and stays installed as the fallback: `CLAUDE_LOCAL_MODEL=qwen3.6:27b claude-local`. `qwen3-coder-next` (80B-A3B MoE) also passed and is ~2.5× faster; it is the model now served full-time by `llama-server` on :8080. The strongest new candidate is **`Qwen-AgentWorld-35B-A3B`** (round 6): fast builds (5.7 min mean, ~56 tok/s, 22 GB) and 8 of 9 clean on Ollama — one build crashed on a corrupt data file. Served by **oMLX** instead of Ollama (round 7), the same model built ~30 % faster (3.9 min, ~89 tok/s) but 1 of 3 builds was defective, too few runs to tell the engines apart on quality. **`qwen3.8` 27B** failed on Ollama (8 of 9 scored builds defective, mostly timeouts) but built **3 of 3 clean on oMLX** (round 9; 2 of 3 in round 11 after upgrading both engines) — same nvfp4 weights, and Ollama decodes faster; it loses because it re-processes the whole conversation every turn. **`gpt-oss-120b`** (round 10) went 0 for 6 on both engines: on oMLX it finished fast but shipped packages that don't install and skipped the docs; on Ollama it hit the same re-processing problem and timed out. **`Qwen4-35B-A3B`** (round 12, 2026-12-29) is the new front-runner: on oMLX 0.8.9 it built 3 of 3 clean in 4.2 min each at ~115 tok/s, with full test suites and both docs, and on Ollama 0.40.26 it also built 3 of 3 clean (5.7 min mean) with none of the per-turn re-reading that sank qwen3.8 and gpt-oss there. Everything else tested either failed the build or ran out the clock.

> `qwen3.6:27b` was removed from Ollama on 2026-09-23 and re-pulled on 2026-10-15 for round 8, so `claude-local`'s default works again.

> **Chat, not coding:** for Hermes-style conversation, Ollama's prompt cache holds as long as the start of the prompt doesn't change. See [Hermes chat: Ollama prompt-cache test](#hermes-chat-ollama-prompt-cache-test--2026-11-08).

> **gpt-oss-120b for plain chat:** failed as a coding agent (round 10) but is fast and correct in ordinary chat, with a habit of over-answering. See [gpt-oss:120b plain chat](#gpt-oss120b-plain-chat--2026-12-12).

---

## Summary

| Model | Format | Builds | Defective | Mean wall | Gen tok/s | Verdict |
|---|---|---|---|---|---|---|
| `qwen3.6:27b` (Ollama) | GGUF Q4_K_M, 27B dense, 17 GB | 11 | 1 | 13.0 min | ~20–23 | Default until 2026-12-29, now the fallback. Best quality per GB. 0/8 until round 8, when one build shipped no status filter. |
| `Qwen3.6-27B-4bit` (oMLX) | MLX 4-bit, 16 GB | 3 | **0** | 9.3 min | ~33 | Same model on oMLX (round 8): 1.45× decode, same wall time on 3 builds, ~10 GB less peak memory. |
| `qwen3-coder-next:q4_K_M` | GGUF, 80B-A3B MoE, 51 GB | 1 | 0 † | 8.4 min | ~46–62 | Fast and passed. Now on llama-server :8080. |
| `Qwen-AgentWorld-35B-A3B` (Ollama) | GGUF UD-Q4_K_M, 35B-A3B MoE, 22 GB | 9 | 1 | 5.7 min | ~56 | 8/9 clean; one error-handling defect. Needs the Modelfile fix (see round 6). |
| `Qwen-AgentWorld-35B-A3B` (oMLX) | MLX oQ4 (~4.6 bpw), 20 GB | 3 | 1 | **3.9 min** | ~89 | Fastest yet; same model on a different engine (round 7). One build's `done`/`delete` rejected the ids `list` shows. |
| `qwen3.6:27b-mlx` | MLX | 1 | 1 | timeout | n/a | Correct build, but too slow — hit the 30-min cap at 71 turns. |
| `Qwen3.8-27B-nvfp4` (oMLX) | MLX nvfp4, 16 GB | 6 (+1 void) | 1 | 23.4 min | ~32 | Rounds 9 + 11. 5/6 clean (the defect: a timeout one ruff error short), but slow: ~2.5× qwen3.6's build time on the same engine. |
| `qwen3.8:27b` (Ollama MLX) | MLX nvfp4 (tagged `-mlx` until Sep) | 9 (+2 unscored) | 8 | 29.5 min | ~45–55 ‡ | Round 4 2/3, rounds 9 and 11 3/3 each (0.34.3 and 0.40.15) — all defects are timeouts. Cache reuse stops at ~20 K tokens, so it re-reads the rest every turn. |
| `Qwen4-35B-A3B-oQ4e-mtp` (oMLX 0.8.9) | MLX oQ4e (~4.8 bpw), 35B-A3B MoE + 20B n-gram table, 35 GB | 3 | **0** | **4.2 min** | ~115 | Round 12. 3/3 clean, the fastest decode measured here, 36–46 tests per build. Strongest candidate. |
| `qwen4:35b-a3b-nvfp4` (Ollama 0.40.26) | MLX nvfp4, 36 GB | 3 | **0** | 5.7 min | ~109 § | **Default** (since 2026-12-29). Round 12. 3/3 clean too, and Ollama's prompt cache holds for this model (99 % reused). One build took 10.4 min writing 123 tests. |
| `gpt-oss-120b-mxfp4-bf16` (oMLX) | MLX MXFP4 experts + bf16, 116.8B MoE (~5.1B active), 65 GB | 3 | **3** | 12.4 min | ~58 | Round 10. Fast, but sloppy: 2 builds' packages don't install (no `[build-system]`), no build wrote DESIGN.md, 6–7 tests each. |
| `gpt-oss:120b` (Ollama) | GGUF MXFP4, 65 GB | 3 | **3** | timeout | ~49 | Round 10. ~60 s per turn for ~100 output tokens — re-prefills ~45 K tokens every turn. 32–36 turns in 30 min. |
| `qwen3.8:27b` (GGUF, deleted) | GGUF Q4_K_M | 3 | **3** | timeout | 15.7 | Reasons instead of acting (8 turns/build). |
| `Qwen3.6-35B-A3B-Kimi-K2.6-Distill` | GGUF Q8_0 | 3 (+1) | **3** | 18.6 min | ~51 | Fast and broken. Do not use. |
| `huihui_ai/qwen3-next-abliterated:80b-a3b-instruct` | GGUF | 1 | **1** | 99 min | ~39 | Failed: 70 ruff errors, empty README. |

† Round 1 was scored by independently re-running the model's own tests + ruff + a doc check, not by the black-box acceptance test used from round 2 on.
‡ Direct-benchmark decode (rounds 9 and 11); its builds timed out, so there are no in-build numbers.
§ Output tokens divided by wall time for the whole build (the harness gets no decode samples from Ollama 0.40), so it understates decode speed.

---

## The task

The same prompt every round — [`taskcli-harness/taskcli-prompt.txt`](taskcli-harness/taskcli-prompt.txt): build `taskcli`, a Python CLI task tracker with a strict three-layer split (`core` / `storage` / `cli`), JSON persistence, `add` / `list [all|open|done]` / `done` / `delete`, type hints, docstrings, error handling, a `pyproject.toml` console script, pytest tests, a clean `ruff check`, and `README.md` + `docs/DESIGN.md`. The agent works unattended with no confirmations.

## How builds are scored

From round 2 on, a build is judged by [`acceptance-test.py`](taskcli-harness/acceptance-test.py), which **drives the real CLI** as a user would — it does not trust the model's own test suite. Each problem is a defect code: `cli-unusable` (won't install or `--help` fails), `add-broken`, `list-broken`, `done-broken`, `delete-broken`, `ids-not-discoverable`, `help-contradiction` (help advertises something that fails), `pytest-fails`, `ruff-fails`, `missing-doc`, `no-status-filter` (no form of `list` shows only open or only done tasks), and `build-timeout`. **A build is defective if it has any defect code.**

Rules that came out of getting this wrong:

- **A model's own green tests prove nothing.** One build shipped 26 passing tests and clean ruff while `list all` was broken — the test only checked that argparse *accepted* the string.
- **Isolate `HOME` per build.** Builds default to different storage paths under `$HOME` with incompatible schemas; without isolation one build's data makes the next look broken.
- **Only treat `{...}` argparse choices as advertised.** Scraping help prose picks up phrases like "(default: show all)" and invents contradictions.
- **A timeout is a defect.** Builds are capped at 30 min (`TASKCLI_TIMEOUT_S=1800`); an assistant that needs 40 min per task is unusable whether or not it would eventually be right. macOS has no `timeout(1)`, so the runner kills the whole process group.
- **Probe for what the prompt asks, not for a command name.** The prompt says "mark a task done by id"; a build that ships `mark <id>` instead of `done <id>` is fine. And check that a required feature *exists*, not only that advertised features work: until round 8 a build with no status filter at all passed, because only filters named in `--help` were tested. Both fixed 2026-10-15 (`no-status-filter` defect code); all 27 kept builds were re-scored and only that build's score changed.
- **Score from the defect code list, not `defect_count`.** A bug made `cli-unusable` builds report `defect_count: null`, which the aggregator turned into 0 — the worst build in a round was reported as the best. Fixed.

---

## Round 1 — 2026-06-23: first comparison

One build per model. Scored by re-running pytest + ruff and checking the docs.

| Model | Result | Wall | Turns | Output tokens | Notes |
|---|---|---|---|---|---|
| `qwen3-coder-next:q4_K_M` | ✅ pass | 8m24s | 73 | 14.9 K (2.65 M input) | 47 tests, ruff clean, full docs. Fastest. |
| `qwen3.6:27b` | ✅ pass | 14m52s | — | — | Best docs (166-line DESIGN.md), cleanest design. ~20 tok/s, 19 GB resident. |
| `qwen3-next-abliterated:80b-a3b-instruct` | ❌ fail | 98m56s | 79 | 26.4 K | Exit 1, 70 ruff errors, empty README. |

**Takeaway:** coder/instruct tuning and tool-call reliability matter more than size. The abliterated (uncensored) 80B could not hold a multi-step agent loop together. `qwen3.6:27b` became the `claude-local` default.

Run reports: [coder-next](results/2026-06-23-qwen3-coder-next.txt) · [qwen3.6](results/2026-06-23-qwen36-27b.txt) · [abliterated 80B](results/2026-06-23-qwen3-next-abliterated-80b.txt)

## Round 2 — 2026-07-30: qwen3.6 vs Kimi-K2.6 distill

Candidate: `hf.co/lordx64/Qwen3.6-35B-A3B-Kimi-K2.6-Reasoning-Distilled-GGUF:Q8_0`, a 35B-A3B MoE. Its first solo build looked excellent — 6m46s, 26 tests passing, ruff clean ([report](results/2026-07-30-kimi-distill-first-build.txt)) — which is exactly why the black-box acceptance test was written. Three builds each:

| Model | Run | Wall | Turns | Gen tok/s | Defects |
|---|---|---|---|---|---|
| qwen3.6:27b | 1 | 829 s | 28 | 20.9 | — |
| qwen3.6:27b | 2 | 814 s | 23 | 20.6 | — |
| qwen3.6:27b | 3 | 592 s | 32 | 21.4 | — |
| Kimi distill | 1 | 835 s | 39 | 52.1 | `cli-unusable` — `pyproject.toml` names a README it never wrote, so the package won't build |
| Kimi distill | 2 | 767 s | 47 | 49.5 | `add-broken`, `list-broken`, `help-contradiction`, `done-broken`, `delete-broken` |
| Kimi distill | 3 | 1744 s | 0 | 52.1 | `cli-unusable` — produced an empty `src/` |

**qwen3.6: 0/3 defective. Kimi: 3/3.** 2.4× the throughput is worthless at a 100 % defect rate. Raw: [`2026-07-30-qwen36-vs-kimi-distill.json`](results/2026-07-30-qwen36-vs-kimi-distill.json)

## Round 3 — 2026-08-15: invalid (Ollama 0.32.13 bug)

Aborted after one build. The incumbent came back with 8 defects against its own clean baseline. Cause: Ollama 0.32.13's Qwen renderer rejected non-leading system messages (`chat prompt error: "system message must be at the beginning"` → HTTP 500 on `/v1/messages`, ~3.2 % of calls). A multi-turn agent hits that reliably and dies mid-build, which scores as *model* defects. Fixed upstream in 0.32.14 (commit 87abaa019). `run-comparison.sh` now refuses to run on 0.32.13 (`ALLOW_BROKEN_RENDERER=1` overrides). Kept only as a record: [`2026-08-15-INVALID-ollama-0.32.13.json`](results/2026-08-15-INVALID-ollama-0.32.13.json)

## Round 4 — 2026-08-17: is qwen3.8 an upgrade?

Three builds each, 30-min cap, Ollama 0.32.14+.

| Model | Defective | Timeouts | Mean wall | Mean turns | Gen tok/s |
|---|---|---|---|---|---|
| `qwen3.6:27b` | **0/3** | 0 | 991 s | 40.3 | 19.7 |
| `qwen3.8:27b` (GGUF Q4_K_M) | **3/3** | 3 | 1801 s | 8.3 | 15.7 |
| `qwen3.8:27b-mlx` (nvfp4) | **2/3** | 2 | 1721 s | 50.0 | n/a ‡ |

Per run:

| Model | Run 1 | Run 2 | Run 3 |
|---|---|---|---|
| qwen3.6:27b | ✅ 1153 s, 59 turns | ✅ 745 s, 33 turns | ✅ 1074 s, 29 turns |
| qwen3.8:27b | ❌ timeout, **2 turns**, no package | ❌ timeout, 10 turns, no package | ❌ timeout, 13 turns, package won't build |
| qwen3.8:27b-mlx | ✅ 1560 s, 52 turns | ❌ timeout, 56 turns, import error | ❌ timeout, 42 turns (tests/ruff/docs otherwise fine) |

**The diagnosis is in the turn counts.** qwen3.8 GGUF isn't working slowly — it barely acts. It spends the clock reasoning inside single responses (one was seen at 14,717 tokens against a 32 K per-response ceiling) instead of making tool calls. The MLX build of the same weights averaged 6× the turns and produced the only clean qwen3.8 build, so part of the failure looks like agent-loop plumbing rather than capability. `qwen3.6:27b` stayed the default. Raw: [`2026-08-17-qwen36-vs-qwen38.json`](results/2026-08-17-qwen36-vs-qwen38.json)

‡ The throughput parser only reads llama.cpp log lines; MLX models report nothing (n/a, not zero).

## Round 5 — 2026-08-22/23: MLX follow-up (incomplete)

The full 3-build round takes ~4 h and was killed three times, so it was split into one-build chunks ([`run-chunk.sh`](taskcli-harness/run-chunk.sh)). Only chunk 1 finished:

| Model | Result |
|---|---|
| `qwen3.6:27b` (GGUF) | ✅ 739 s, 31 turns, 20.4 tok/s |
| `qwen3.6:27b-mlx` | ❌ timeout at 1800 s — but 71 turns and a correct build (tests, ruff, docs all pass). Too slow, not wrong. |
| `qwen3.8:27b-mlx` | not scored — the Claude Code session errored out after 2 turns / 107 s |

**No-thinking experiment.** Since qwen3.8 burns its turns reasoning, [`nothink-proxy.py`](taskcli-harness/nothink-proxy.py) sits between Claude Code and Ollama and rewrites every request to `thinking: {"type": "disabled"}` — the only form this Ollama honours on `/v1/messages`, and one Claude Code never sends. Result with `qwen3.8:27b-mlx`: **timed out at 1800 s with no output at all** ([report](results/2026-08-23-qwen38-mlx-nothink.txt)). Inconclusive — it didn't show whether turning thinking off helps. The round was not resumed.

Raw: [`2026-08-23-qwen36-gguf-vs-mlx-partial.json`](results/2026-08-23-qwen36-gguf-vs-mlx-partial.json)

## Round 6 — 2026-09-29: Qwen-AgentWorld-35B-A3B

Candidate: [`Qwen/Qwen-AgentWorld-35B-A3B`](https://huggingface.co/Qwen/Qwen-AgentWorld-35B-A3B) (2026-06-22, Qwen3.5-35B-A3B base), GGUF `unsloth/Qwen-AgentWorld-35B-A3B-GGUF:UD-Q4_K_M` (22 GB — fits beside the resident llama-server coder, so no `ai-mem big`). It is a *language world model*: trained to simulate agent environments (predict the next tool/terminal state) with long chain-of-thought, and claimed to transfer to acting as the agent. Long per-turn reasoning is how qwen3.8 failed, so turn counts were the thing to watch. Ollama 0.34.3, three builds, 30-min cap.

**The raw `hf.co` pull cannot be benchmarked.** Ollama renders it with the GGUF's embedded Jinja chat template, which calls `raise_exception('System message must be at the beginning.')` on any non-leading system message — the round-3 Ollama 0.32.13 failure, now shipped inside the model file. Claude Code sends those mid-conversation, so the first build died at turn 1 with HTTP 500 after 180 s ([report](results/2026-09-29-INVALID-agentworld-jinja-500.txt)); the round was stopped rather than record three harness failures as model defects. Fix: re-create the same weights with Ollama's built-in Qwen3.5 renderer, exactly as the official `qwen3.5:35b-a3b` library model is configured, plus the model card's sampling — [`agentworld.Modelfile`](taskcli-harness/agentworld.Modelfile):

```
FROM hf.co/unsloth/Qwen-AgentWorld-35B-A3B-GGUF:UD-Q4_K_M
RENDERER qwen3.5
PARSER qwen3.5
PARAMETER temperature 0.6
PARAMETER top_p 0.95
PARAMETER top_k 20
```

`ollama create agentworld:35b-a3b-q4km -f agentworld.Modelfile`. A mid-conversation system message then returns a correct tool call instead of a 500.

| Run | Wall | Turns | Gen tok/s | Output tokens | Result |
|---|---|---|---|---|---|
| 1 | 287 s | 36 | 61.3 | 15.7 K | ✅ 35 tests, ruff clean, README 122 / DESIGN 139 lines |
| 2 | 357 s | 52 | 58.2 | 17.8 K | ❌ `crash-on-corrupt-db` — traceback on a malformed JSON file (the prompt requires handling it). Everything else works. |
| 3 | 485 s | 46 | 49.2 | 19.8 K | ✅ 36 tests, ruff clean, README 215 / DESIGN 118 lines |
| 4 | 323 s | 29 | 61.3 | 18.6 K | ✅ 21 tests, ruff clean, README 97 / DESIGN 98 lines |
| 5 | 301 s | 40 | 55.9 | 14.5 K | ✅ 30 tests, ruff clean, README 106 / DESIGN 156 lines |
| 6 | 317 s | 34 | 48.1 | 12.7 K | ✅ 28 tests, ruff clean, README 146 / DESIGN 134 lines |

Runs 4–6 are a second batch run the same day (tag `aw2`) to firm up the defect rate after the first batch came back 1/3.

**1/6 defective, mean 345 s, 39.5 turns, ~56 tok/s.** The world-model training did not stall the loop: it averaged 40 turns per build (qwen3.6 ~34, qwen3.8 GGUF 8.3) and finished every build in under 8½ minutes — 2.5× faster than the `qwen3.6:27b` mean for ~30 % more memory (22 vs 17 GB). The one defect is a real error-handling miss, not a broken command, and the second batch was 3/3 clean, so 1/6 looks like an occasional miss rather than a pattern. It still keeps AgentWorld just behind `qwen3.6:27b`'s 0/8 record. Not compared same-day: `qwen3.6:27b` is no longer installed, so its recorded baseline stands in. Raw: [batch 1](results/2026-09-29-agentworld-35b-a3b.json) · [batch 2](results/2026-09-29-agentworld-35b-a3b-batch2.json)

**Harness fix in this round:** the end-of-round summary in `run-comparison.sh` still counted defective builds from `defect_count`, the bug described above; it now counts from the defect code list.

## Round 7 — 2026-10-15: same model, oMLX vs Ollama

Question: does serving the model with [oMLX](https://github.com/jundot/omlx) (an MLX inference server for Apple Silicon with continuous batching and a RAM + SSD prefix cache) instead of Ollama make agent builds faster or better? Model: [`mlx-community/Qwen-AgentWorld-35B-A3B-oQ4`](https://huggingface.co/mlx-community/Qwen-AgentWorld-35B-A3B-oQ4), oMLX's own mixed-precision quant (~4.6 bpw, 19.9 GB), against round 6's Ollama build (GGUF UD-Q4_K_M). Same sampling on both (temp 0.6, top_p 0.95, top_k 20 — [`omlx/model_settings.json`](omlx/model_settings.json)). oMLX 0.7.0 in a uv venv on 127.0.0.1:8000; Ollama 0.34.3. **llama-server was stopped** (`ai-mem big`) for the whole round, and before each build the other engine's copy was unloaded, so each build had the machine to itself. Ollama was re-run as a control (`awc`) because round 6's builds had the coder resident.

oMLX needs no Modelfile-style fix: it rewrites mid-conversation system messages as user notes instead of failing, and Anthropic `/v1/messages` tool calls work. Claude Code talks to it directly (`ANTHROPIC_BASE_URL=http://127.0.0.1:8000`); `claude-local` only knows Ollama's API.

**Direct measurements first** (no agent; [`omlx/prefill-bench.py`](omlx/prefill-bench.py), [`omlx/interleave-bench.py`](omlx/interleave-bench.py)):

| | oMLX | Ollama |
|---|---|---|
| Decode, 7 K-token prompt | **103 tok/s** | 75 tok/s |
| Decode, 26 K-token prompt | **91 tok/s** | 67 tok/s |
| Prefill, cold | 2,000–2,200 tok/s | 1,640–2,000 tok/s |
| 26 K prompt, cold → first token | 12.8 s | 15.7 s |
| Same conversation, next turn | 1.1 s | 1.7 s |
| …after two other 26 K conversations in between | 1.2 s | 1.7 s |
| Two 7 K requests at once, wall | 7.1 s | 8.5 s |
| Memory (process / model) | 20 GB, peak 25 | 23.5 GB at 2 × 64 K ctx |

The prefix cache is **not** oMLX's advantage for this model: Ollama also kept each conversation's prefix and served the next turn in under 2 s, even with other conversations in between. The gain is decode speed. Raw: [`2026-10-15-agentworld-omlx-vs-ollama-direct.jsonl`](results/2026-10-15-agentworld-omlx-vs-ollama-direct.jsonl)

**taskcli builds**, interleaved oMLX / Ollama, 30-min cap:

| Engine | Run | Wall | Turns | Gen tok/s | Output tokens | Result |
|---|---|---|---|---|---|---|
| oMLX | 1 | 255 s | 41 | 88.6 | 14.8 K | ❌ `done-broken`, `delete-broken` — `list` prints an 8-char id prefix, but `done`/`delete` only accept the full UUID. Its own 27 tests pass. |
| oMLX | 2 | 206 s | 29 | 89.8 | 13.8 K | ✅ 34 tests, ruff clean, README 198 / DESIGN 150 lines |
| oMLX | 3 | 243 s | 38 | 88.7 | 15.8 K | ✅ 39 tests, ruff clean, README 125 / DESIGN 122 lines |
| Ollama | 1 | 293 s | 39 | 61.3 | 15.3 K | ✅ 32 tests, ruff clean, README 159 / DESIGN 149 lines |
| Ollama | 2 | 406 s | 34 | 52.9 | 16.7 K | ✅ 31 tests, ruff clean, README 130 / DESIGN 194 lines |
| Ollama | 3 | 309 s | 32 | 56.4 | 14.4 K | ✅ 29 tests, ruff clean, README 123 / DESIGN 139 lines |

| Engine | Defective | Mean wall | Mean turns | Gen tok/s | Peak system memory |
|---|---|---|---|---|---|
| oMLX | 1/3 | **235 s** | 36.0 | **89.0** | 42.9–44.8 GB |
| Ollama | 0/3 | 336 s | 35.0 | 56.9 | 44.6–45.3 GB |

**oMLX builds ~30 % faster at the same turn count and memory; quality is not distinguishable on 3 runs.** Per build, oMLX served 94–96 % of prompt tokens from its cache and prefilled the rest at ~1,000–1,200 tok/s; Ollama's builds prefilled at ~560–620 tok/s. Peak memory is system-wide (baseline ~20 GB of other services), so each engine added ~23–25 GB; swap stayed flat at 24.1 GB. The oMLX defect is a real usability bug, of the same "works in its own tests, fails as a user" kind the acceptance test was written for; with it AgentWorld stands at 1/9 on Ollama and 1/3 on oMLX. Raw: [`2026-10-15-agentworld-omlx-vs-ollama.json`](results/2026-10-15-agentworld-omlx-vs-ollama.json)

Not answered here: the dense `qwen3.8:27b` (Hermes' model) already runs on Ollama's MLX engine, so these MoE numbers don't predict whether oMLX helps it.

**Harness changes in this round:** a model named `omlx/<id>` is run against oMLX instead of Ollama; `run-comparison.sh` unloads the other engine before each build; every build samples system memory and swap every 10 s; and the summary adds mean turns and peak memory. oMLX throughput comes from the difference between `/api/status` snapshots taken before and after the build.

## Round 8 — 2026-10-15: qwen3.6 27B, oMLX vs Ollama

Round 7's setup applied to the incumbent. oMLX: [`mlx-community/Qwen3.6-27B-4bit`](https://huggingface.co/mlx-community/Qwen3.6-27B-4bit) (plain 4-bit affine, group size 64, 16 GB; oMLX loads it with its VLM engine because the checkpoint carries vision weights), sampling copied from Ollama's library model (temp 1.0, top_p 0.95, top_k 20, min_p 0). Ollama: `qwen3.6:27b` re-pulled (it had been removed 2026-09-23) as a same-day control. llama-server stopped, the other engine unloaded before each build. Both pass the mid-conversation system message and tool-call checks.

**Direct measurements** ([`omlx/prefill-bench.py`](omlx/prefill-bench.py) with `BENCH_OLLAMA_MODEL=qwen3.6:27b BENCH_OMLX_MODEL=qwen3.6-27b-4bit`):

| | oMLX | Ollama |
|---|---|---|
| Decode, 7 K-token prompt | **37 tok/s** | 20–21 tok/s |
| Decode, 26 K-token prompt | **34 tok/s** | 17–19 tok/s |
| Prefill, cold | ~320–350 tok/s | ~280–300 tok/s |
| 26 K prompt, cold → first token | 80 s | 92 s |
| Same conversation, next turn | **4.7 s** | 8.6 s |

The dense 27B gains more from oMLX than the MoE did (1.8× decode vs 1.35×). Raw: [`2026-10-15-qwen36-omlx-vs-ollama-direct.jsonl`](results/2026-10-15-qwen36-omlx-vs-ollama-direct.jsonl)

**taskcli builds**, interleaved, 30-min cap:

| Engine | Run | Wall | Turns | Gen tok/s | Output tokens | Result |
|---|---|---|---|---|---|---|
| oMLX | 1 | 622 s | 35 | 33.1 | 15.5 K | ✅ 43 tests, ruff clean, README 74 / DESIGN 84 lines |
| oMLX | 2 | 507 s | 25 | 33.7 | 12.0 K | ✅ 22 tests, ruff clean, README 77 / DESIGN 87 lines |
| oMLX | 3 | 551 s | 40 | 33.1 | 13.8 K | ✅ 38 tests, ruff clean, README 87 / DESIGN 81 lines |
| Ollama | 1 | 441 s | 25 | 23.5 | 7.8 K | ❌ `no-status-filter` — `list` takes no arguments at all; the prompt requires all / open / done filtering. (First scored `done-broken`: the command is `mark <id>`, which works — see the scoring rules.) |
| Ollama | 2 | 737 s | 37 | 22.4 | 12.8 K | ✅ 35 tests, ruff clean, README 85 / DESIGN 70 lines |
| Ollama | 3 | 560 s | 25 | 23.1 | 10.2 K | ✅ 26 tests, ruff clean, README 78 / DESIGN 101 lines |

| Engine | Defective | Mean wall | Mean turns | Gen tok/s | Peak system memory |
|---|---|---|---|---|---|
| oMLX | **0/3** | 560 s | 33.3 | **33.3** | 40.7–42.9 GB |
| Ollama | 1/3 | 579 s | 29.0 | 23.0 | 46.2–53.2 GB |

**Same wall clock despite 1.45× faster decode.** The oMLX builds did more: more turns (33 vs 29) and more output (12–15.5 K vs 7.8–12.8 K tokens), and decode time dominates a dense model's build (357–468 s of each oMLX build). Per build, oMLX served 93–98 % of prompt tokens from cache and prefilled the rest at 220–270 tok/s; Ollama's prefill ran at 150–190 tok/s. Ollama's `qwen3.6:27b` now ships `draft_num_predict 3` (speculative drafting), which likely explains its ~23 tok/s in builds versus ~20 in earlier rounds and in the direct test. Memory: oMLX peaked ~10 GB lower (the baseline is ~18 GB of other services; Ollama reserves 2 × 64 K context and loads the vision projector).

So for qwen3.6 oMLX doesn't make builds finish sooner, but it ran them clean on less memory, and its faster decode shows up directly in interactive use (first-token and per-token latency). The Ollama defect is the model's, not the engine's — qwen3.6 now stands at 1/11 on Ollama. Raw: [`2026-10-15-qwen36-omlx-vs-ollama.json`](results/2026-10-15-qwen36-omlx-vs-ollama.json) (Ollama run 1 carries its original score under `rescored`).

Earlier, Ollama's *own* MLX engine ran this model correctly but timed out at 71 turns (round 5). oMLX's MLX build needed 25–40 turns and finished in ~9 min, so that slowness was the engine, not MLX.

---

## Round 9 — 2026-10-21: qwen3.8 27B, oMLX vs Ollama

The same engine trial for qwen3.8 — the model Hermes runs, and the one that failed round 4. This time both engines get **identical weights**: oMLX serves [`mlx-community/Qwen3.8-27B-nvfp4`](https://huggingface.co/mlx-community/Qwen3.8-27B-nvfp4) (alias `qwen3.8-27b-nvfp4`), and Ollama's `qwen3.8:27b` is now the nvfp4 safetensors build on Ollama's own MLX engine (the round-4 `qwen3.8:27b-mlx`; server 0.34.3). Sampling copied from Ollama's library model (temp 1.0, top_p 0.95, top_k 20, min_p 0). llama-server stopped, other engine unloaded before each build. Tool calls checked on oMLX before the run.

**Direct measurements** (`BENCH_OLLAMA_MODEL=qwen3.8:27b BENCH_OMLX_MODEL=qwen3.8-27b-nvfp4`):

| | oMLX | Ollama |
|---|---|---|
| Decode, 7 K-token prompt | 37 tok/s | **50–53 tok/s** |
| Decode, 26 K-token prompt | 33 tok/s | **42–52 tok/s** |
| Prefill, cold | ~310 tok/s | ~295 tok/s |
| 26 K prompt, cold → first token | 83 s | 87 s |
| Same conversation, next turn | 4.7 s | 4.0 s |
| …after two other 26 K conversations in between | 4.9 s | 4.0 s |
| Two 7 K requests at once, wall | 44 s (served one after the other) | 45 s (in parallel) |

The first reversal in the oMLX trial: on nvfp4 Ollama's MLX engine decodes ~35 % faster. oMLX's 33–37 tok/s matches what it gets from qwen3.6's plain 4-bit build, so its nvfp4 path is probably just not as tuned. Raw: [`2026-10-21-qwen38-omlx-vs-ollama-direct.jsonl`](results/2026-10-21-qwen38-omlx-vs-ollama-direct.jsonl)

**taskcli builds**, interleaved, 30-min cap:

| Engine | Run | Wall | Turns | Gen tok/s | Output tokens | Result |
|---|---|---|---|---|---|---|
| oMLX | 1 | — | — | — | — | **void** — overlapped the direct benchmark on the same server (which also unloaded the model mid-build); replaced by run 4 |
| oMLX | 2 | 1502 s | 20 | 31.6 | 36.6 K | ✅ 37 tests, ruff clean, README 132 / DESIGN 158 lines |
| oMLX | 3 | 1483 s | 38 | 31.2 | 41.4 K | ✅ 48 tests, ruff clean, README 196 / DESIGN 158 lines |
| oMLX | 4 | 1191 s | 22 | 31.8 | 33.2 K | ✅ 45 tests, ruff clean, README 117 / DESIGN 116 lines |
| Ollama | 1 | timeout | 16 § | n/a | 23.7 K § | ❌ `build-timeout`, `cli-unusable` |
| Ollama | 2 | timeout | 17 § | n/a | 27.1 K § | ❌ `build-timeout`, `cli-unusable` |
| Ollama | 3 | timeout | 15 § | n/a | 26.5 K § | ❌ `build-timeout`, `pytest-fails`, `ruff-fails` |

§ A timed-out build writes no Claude Code usage report; these are counted from the session transcripts (model responses, output tokens).

| Engine | Defective | Mean wall | Mean turns | Gen tok/s | Peak system memory |
|---|---|---|---|---|---|
| oMLX | **0/3** | **1392 s** | 26.7 | 31.5 | 45.9–48.8 GB |
| Ollama | 3/3 | 1800 s (cap) | ~16 | n/a | 65.8–67.3 GB |

**Ollama decodes faster and still loses — on context handling.** Its builds took about **2 minutes per turn** even when the model wrote only a few hundred tokens: ~1,600 output tokens a turn is ~35 s of decode at its speed, and the rest matches re-prefilling a 20–30 K-token conversation from scratch at ~300 tok/s. oMLX served **84–98 %** of each build's prompt tokens from its prefix cache and spent 145–337 s per build on prefill in total. Ollama's cache did hold in the direct benchmark's simple repeat-the-prefix test, so something in Claude Code's real request pattern breaks it on Ollama's MLX engine. That is an inference from the timing — Ollama's log is jax's, and the harness's Ollama throughput parser found no samples on 0.34.3 — not a confirmed cause. Memory: oMLX peaked ~18 GB lower.

So qwen3.8 is **not** incapable of agent work, as the round-4 GGUF builds suggested: on oMLX it went 3/3 clean (its tests, ruff and docs all good). It is slow, though — 23 min per build against qwen3.6's 9 min on the same engine — so it is not a `claude-local` candidate. The finding matters for **Hermes**, which runs qwen3.8 on Ollama: slow replies there are probably this same per-turn re-prefill. Raw: [`2026-10-21-qwen38-omlx-vs-ollama.json`](results/2026-10-21-qwen38-omlx-vs-ollama.json) (run 1 is the void build), [`2026-10-21-qwen38-omlx-replacement.json`](results/2026-10-21-qwen38-omlx-replacement.json) (run 4). Round 10 shows the same per-turn re-prefill on a GGUF model, so it is not specific to Ollama's MLX engine.

---

## Round 10 — 2026-10-27: gpt-oss-120b, oMLX vs Ollama

OpenAI's open-weight 116.8B MoE (~5.1B active per token), already on Ollama as `gpt-oss:120b` (GGUF, MXFP4 experts, 65 GB). oMLX gets the matching MLX build, [`mlx-community/gpt-oss-120b-mxfp4-bf16`](https://huggingface.co/mlx-community/gpt-oss-120b-mxfp4-bf16) (MXFP4 experts, bf16 for the rest, 65.2 GB; alias `gpt-oss-120b-mxfp4`), so both run the same quantization scheme. Sampling: temp 1.0, top_p 1.0, reasoning effort medium on both (Ollama's Harmony default; set via `chat_template_kwargs` on oMLX, which has its own Harmony parser). At 65 GB it does not fit beside the coder: llama-server stopped (`ai-mem big`), the other engine unloaded before each build. Both engines passed a tool-call + mid-conversation-reminder smoke test through `/v1/messages` first.

**Direct measurements** (`BENCH_OLLAMA_MODEL=gpt-oss:120b BENCH_OMLX_MODEL=gpt-oss-120b-mxfp4`):

| | oMLX | Ollama |
|---|---|---|
| Decode, 6 K-token prompt | **80 tok/s** | 64 tok/s |
| Decode, 24 K-token prompt | **67 tok/s** | 58 tok/s |
| Prefill, cold | ~820–920 tok/s | ~820–970 tok/s |
| 24 K prompt, cold → first token | 28.6 s | 29.2 s |
| Same conversation, next turn | 2.1 s | **0.2 s** |
| …after two other 24 K conversations in between | 2.1 s | **0.9 s** |
| Two 6 K requests at once, wall | 17.8 s | 16.7 s |

Prefill is ~2.8× the dense 27Bs' (few active parameters). oMLX decodes 16–25 % faster, but is slower to resume a conversation: it reused 23,552 of 23,828 tokens and still took 2.1 s, likely because its RAM cache tier is set to 0 (`hot_cache_max_size`), so cached blocks are read back from SSD every turn — an inference, not measured. Raw: [`2026-10-27-gptoss-omlx-vs-ollama-direct.jsonl`](results/2026-10-27-gptoss-omlx-vs-ollama-direct.jsonl)

**taskcli builds**, interleaved, 30-min cap:

| Engine | Run | Wall | Turns | Gen tok/s | Output tokens | Result |
|---|---|---|---|---|---|---|
| oMLX | 1 | 1051 s | 103 | 54.3 | 44.1 K | ❌ `cli-unusable` — no `[build-system]`, so uv never installs the `taskcli` command; the package sits half in `src/taskcli/`, half in a stray top-level `taskcli/`. 6 tests, ruff 5 errors, no DESIGN.md |
| oMLX | 2 | 695 s | 85 | 57.8 | 27.7 K | ❌ `missing-doc` — no DESIGN.md. CLI works, 7 tests, ruff clean, README 64 lines |
| oMLX | 3 | 487 s | 63 | 61.8 | 21.9 K | ❌ `cli-unusable` — no `[build-system]`, entry point `src.taskcli.cli:main`. No README or DESIGN.md, 6 tests, ruff 2 errors |
| Ollama | 1 | timeout | 34 § | 47.5 | 12.1 K § | ❌ `build-timeout`, `ruff-fails` (15 tests pass, README 76 / DESIGN 72 lines) |
| Ollama | 2 | timeout | 36 § | 51.1 | 12.5 K § | ❌ `build-timeout`, `ruff-fails` (7 tests pass, README 111 / DESIGN 55 lines) |
| Ollama | 3 | timeout | 32 § | 47.5 | 14.4 K § | ❌ `build-timeout`, `cli-unusable` — `ModuleNotFoundError: taskcli` (11 tests pass) |

§ Counted from the session transcripts (a timed-out build writes no usage report).

| Engine | Defective | Mean wall | Mean turns | Gen tok/s | Peak system memory |
|---|---|---|---|---|---|
| oMLX | 3/3 | **744 s** | 83.7 | 58.0 | 79.8–82.4 GB |
| Ollama | 3/3 | 1800 s (cap) | ~34 | 48.7 | 86.8–89.2 GB |

The oMLX defects were reproduced by hand (`uv run taskcli --help` → "Failed to spawn: `taskcli`"); they are the model's. gpt-oss works in many small steps (~100–500 output tokens a turn, up to 103 turns) and is careless about packaging and docs, where the qwen models wrote 30–48 tests and both docs. oMLX served 97–98 % of every build's prompt tokens from cache.

**Ollama's builds timed out on the same problem as round 9.** Turns took ~60 s each while writing only ~100 tokens (~2 s of decode); the rest matches re-prefilling the whole ~45 K-token conversation at ~820 tok/s every turn. The timed-out builds were not far off — two had passing tests and both docs, only ruff errors left. This is a GGUF model, so the cause is not Ollama's MLX engine. A likely common factor: neither model has a plain full-attention cache — gpt-oss uses sliding-window attention on half its layers, qwen3.8 has recurrent (linear-attention) layers — so the cache can't be trimmed back to an arbitrary earlier point. When Claude Code changes something early in the conversation, Ollama would have to start over, while oMLX keeps cache snapshots at message boundaries (its log shows "Using boundary cache snapshot"). The direct benchmark only ever appends, which is why it never shows this. Unconfirmed — it needs a benchmark case that edits an earlier message.

**Verdict:** not a `claude-local` model on either engine. Raw: [`2026-10-27-gptoss-omlx-vs-ollama.json`](results/2026-10-27-gptoss-omlx-vs-ollama.json)

---

## Round 11 — 2026-11-08: qwen3.8 27B again, oMLX 0.7.3 vs Ollama 0.40.15

Round 9 repeated after upgrading both engines: oMLX 0.7.0 → **0.7.3**, Ollama 0.34.3 → **0.40.15**. Same nvfp4 weights, sampling and settings as round 9; llama-server stopped (`ai-mem big`). Question: does either upgrade change speed, and does Ollama 0.40 still re-process the whole conversation every Claude Code turn?

**Direct measurements** (same cases as round 9):

| | oMLX 0.7.3 | Ollama 0.40.15 |
|---|---|---|
| Decode, 7 K-token prompt | 38 tok/s | **51–56 tok/s** |
| Decode, 26 K-token prompt | 34 tok/s | **43–48 tok/s** |
| Prefill, cold | ~310–335 tok/s | ~300–325 tok/s |
| 26 K prompt, cold → first token | 84 s | 87 s |
| 26 K conversation, next turn | 6.2 s | **5.6 s** |
| 7 K conversation, next turn | **8.9 s** | 21.3 s (full re-prefill) |

Neither upgrade moved the numbers: within a few percent of round 9 on both engines. Ollama's 7 K next-turn miss is the same one 0.34.3 showed — a short prompt sits below the hybrid model's first cache checkpoint, so nothing is reused. Raw: [`2026-11-08-qwen38-omlx073-vs-ollama040-direct.jsonl`](results/2026-11-08-qwen38-omlx073-vs-ollama040-direct.jsonl)

**taskcli builds**, interleaved, 30-min cap:

| Engine | Run | Wall | Turns | Gen tok/s | Result |
|---|---|---|---|---|---|
| oMLX | 1 | timeout | 11 § | 32.4 | ❌ `build-timeout`, `ruff-fails` (1 error) — tests pass, README 165 / DESIGN 127 lines; nearly done |
| oMLX | 2 | 1556 s | 36 | 32.6 | ✅ tests pass, ruff clean, README 174 / DESIGN 197 lines |
| oMLX | 3 | 900 s | 24 | 34.0 | ✅ tests pass, ruff clean, README 170 / DESIGN 159 lines |
| Ollama | 1 | timeout | 12 § | n/a | ❌ `build-timeout`, `ruff-fails`, `missing-doc` (no DESIGN.md) |
| Ollama | 2 | timeout | 23 § | n/a | ❌ `build-timeout`, `pytest-fails` (8 of 44 fail), `ruff-fails` |
| Ollama | 3 | timeout | 20 § | n/a | ❌ `build-timeout`, `ruff-fails` (3 errors) |

§ Counted from the session transcripts (a timed-out build writes no usage report).

| Engine | Defective | Mean wall | Gen tok/s | Prompt served from cache | Peak system memory |
|---|---|---|---|---|---|
| oMLX 0.7.3 | 1/3 | 1419 s | 33.0 | 92–97 % | 48.2–53.5 GB |
| Ollama 0.40.15 | 3/3 | 1800 s (cap) | n/a | ~20 K tokens per turn, flat | 66.3–72.3 GB |

**Ollama 0.40 still re-processes the conversation every turn — and now its log shows where.** 0.40 logs each request's prefix-cache hit (`cache hit total= matched=`). Across the builds, `matched` stayed at **~19.9–20.3 K tokens** every turn while the prompt grew to 36–52 K, so everything after the first ~20 K (the system prompt and tool schemas, roughly) was re-read each turn. That confirms round 9's inference from timing. The likely mechanism: the qwen3.8 renderer drops earlier turns' thinking blocks from the prompt, so the conversation the model sees differs from what was cached right after the first assistant turn; a full-attention cache would simply be trimmed back to that point, but qwen3.8's recurrent (Gated DeltaNet) layers can only rewind to a saved checkpoint, and the last one that still matches is ~20 K in. Still an inference — the [Hermes chat test](#hermes-chat-ollama-prompt-cache-test--2026-11-08) (thinking off, append-only) reused its cache fine on the same model, which fits.

oMLX's one defect is a timeout one ruff error short of clean; with round 9 that is 5 of 6 clean, ~23 min per build. Ollama 0.40 loads qwen3.8 at ~30 GB with a 64 K context, and its builds peaked ~15–20 GB higher than oMLX's.

**Verdict:** the upgrades change nothing. qwen3.8 still needs oMLX for agent work, and stays too slow for `claude-local`. Raw: [`2026-11-08-qwen38-omlx073-vs-ollama040.json`](results/2026-11-08-qwen38-omlx073-vs-ollama040.json)

---

## Round 12 — 2026-12-29: Qwen4-35B-A3B, oMLX 0.8.9 vs Ollama 0.40.26

Alibaba's Qwen4-35B-A3B (2026-12-03): a 35B mixture-of-experts model with 3B active per token, plus a 20B n-gram embedding table and an MTP (multi-token prediction) head — 56.8B stored weights in all. Hybrid linear + sparse attention, 1M-token native context, image input, Apache 2.0.

**Setup.** oMLX upgraded 0.7.3 → **0.8.9** (release wheel, sha256 checked; Qwen4 needs the 0.8 line). Model [`mlx-community/Qwen4-35B-A3B-oQ4e-mtp`](https://huggingface.co/mlx-community/Qwen4-35B-A3B-oQ4e-mtp): mixed-precision ~4.8 bits/weight, 35.2 GB on disk, 33 GB loaded with the n-gram table in memory. Alias `qwen4-35b-a3b-oq4e`; the model card's thinking-mode sampling (temp 1.0, top_p 0.95, top_k 20, min_p 0) and its default reasoning effort (high). Tool calling and a mid-conversation system reminder passed a smoke test through `/v1/messages` first. Harness tag `q4om`, 3 builds.

**Ollama side.** The daemon was on 0.40.19 when the oMLX builds ran, which cannot load Qwen4 (`unknown pre-tokenizer type: 'qwen4'`; support came in 0.40.21). After a restart on **0.40.26** the same day: [`qwen4:35b-a3b-nvfp4`](https://ollama.com/library/qwen4) (Ollama's MLX engine, 36 GB, library sampling = the same values, thinking default high), harness tag `q4c`, 3 builds. It loaded at 24.6 GB for a single short request and stood at 42 GB after the builds.

One difference from rounds 7–11: `llama-server` was left asleep (~0.5 GB) instead of stopped.

**oMLX:**

| Build | Wall | Turns | Output tokens | Decode | Prompt tokens from cache | Tests | Defects |
|---|---|---|---|---|---|---|---|
| 1 | 269 s | 46 | 27,423 | 114.6 tok/s | 95 % | 41 | 0 |
| 2 | 225 s | 24 | 24,428 | 116.1 tok/s | 95 % | 46 | 0 |
| 3 | 262 s | 23 | 28,080 | 115.2 tok/s | 96 % | 36 | 0 |
| **Mean** | **252 s (4.2 min)** | 31 | | **115.3 tok/s** | | | **0 / 3** |

**Ollama:**

| Build | Wall | Turns | Output tokens | Output tok/s over the build | Tests | Defects |
|---|---|---|---|---|---|---|
| 1 | 624 s | 99 | 67,658 | 109.7 | 123 | 0 |
| 2 | 176 s | 47 | 18,693 | 108.5 | 40 | 0 |
| 3 | 230 s | 52 | 24,824 | 109.4 | 44 | 0 |
| **Mean** | **343 s (5.7 min)** | 66 | | | | **0 / 3** |

Ollama's builds also passed with no defects. Build 1 was not stuck: it kept working for 99 turns and wrote 123 tests and the longest docs of the round (README 217 lines, DESIGN.md 283). Ollama's `prefix_cache` log for the three builds: 174 requests, 8.29 M prompt tokens, **99.3 % matched from cache**, and no request over 20 K tokens fell below 80 %. Peak system memory 71.6–74.6 GB.

All three passed the acceptance test with no defects: pytest and ruff clean, README (135–153 lines) and DESIGN.md (149–193 lines) written, `taskcli --help` runs from the installed package. Uncached prefill ran at ~1,400–1,500 tok/s and took 12–25 s per build; the rest of the wall time is decode. Peak system memory 67.8–68.8 GB (the machine started each build at ~66 GB used with the model loaded), swap flat.

**Findings:**
- **Best result of any round.** 3/3 clean at 4.2 min is on par with AgentWorld on oMLX for speed (3.9 min) without that round's defect, and ~2× faster than qwen3.6 on the same engine (9.3 min).
- **Fastest decode measured here**: ~115 tok/s in the agent loop, ~140 tok/s in plain chat (below), against ~89 for AgentWorld oQ4 and ~33 for qwen3.6 on oMLX.
- **It works in few, large steps**: 23–46 turns and ~25–28 K output tokens per build, where gpt-oss needed 63–103 turns.
- **6 of 6 clean across both engines.** The first model to pass every build on oMLX and on Ollama in the same round.
- **Ollama's re-read problem does not affect Qwen4.** Rounds 9–11 had Ollama re-processing the whole conversation every turn for qwen3.8 and gpt-oss; here 99 % of prompt tokens came from cache, so Ollama is a usable engine for this model with Claude Code. Whether that is the model's architecture or the 0.40.26 engine was not separated.
- **Engines are close on speed.** Output over wall time was ~109 tok/s on Ollama against ~102–109 on oMLX computed the same way; the difference in mean wall time (5.7 vs 4.2 min) is build 1's extra work, not a slower engine. Builds 2 and 3 on Ollama (176 s, 230 s) were as fast as oMLX's.
- **Three builds per engine is a small sample**, and run length varies a lot (23–99 turns).

**Outcome:** `claude-local` now defaults to `qwen4:35b-a3b-nvfp4` on Ollama (no extra server needed). The launcher also sets `CLAUDE_CODE_MAX_CONTEXT_TOKENS=65536`, the context Ollama loads models with: Claude Code does not know local model ids and otherwise assumes a 1M-token window. The model is 25–42 GB loaded, so unlike qwen3.6 it does not fit beside an awake `llama-server` (~49 GB) with much room to spare.

Raw: [`2026-12-29-qwen4-omlx089.json`](results/2026-12-29-qwen4-omlx089.json), [`2026-12-29-qwen4-ollama04026.json`](results/2026-12-29-qwen4-ollama04026.json)

### Plain chat, same day

The 12-turn plain-chat test from the [gpt-oss section](#gpt-oss120b-plain-chat--2026-12-12) ([`chat-test.py`](chat-test.py), now with an oMLX backend: `chat-test.py omlx/<alias>`), through oMLX's `/v1/chat/completions`:

- **Speed:** 139–141 tok/s on every turn. First word of the answer in 0.5–3 s on ten turns, 6–8 s on the two with long thinking (the shell one-liner and the 400-word essay).
- **Correct:** word problem (13), arithmetic (433), three-bullet summary with the $23 million budget, 10 % weight target (16.2 kg), recall across turns (Biscuit, 7), no one has walked on Mars. One slip: the Mars answer says no human has left low Earth orbit, then cites Apollo 11.
- **Length discipline, where gpt-oss failed:** "about 400 words" came back as 423 (gpt-oss 674); a one-line statement about a dog got 67 words and a clarifying question (gpt-oss: a 460-word care guide); the weight question got 282 words (gpt-oss 1,218).
- **Minor misses:** "JSON only" came inside a code fence; the shell one-liner (`du -ah ~ | sort -hr | head -5`) counts directories as well as files, with the files-only form given as a note.


On **Ollama** (`qwen4:35b-a3b-nvfp4`, `/api/chat`) the same test gave the same quality — every answer correct, no slip on the Mars question, 427 words for "about 400" — at 85–148 tok/s (the first four turns ran at 85–90, the rest at 110–148).

Raw: [`2026-12-29-qwen4-omlx-plain-chat.json`](results/2026-12-29-qwen4-omlx-plain-chat.json), [`2026-12-29-qwen4-ollama-plain-chat.json`](results/2026-12-29-qwen4-ollama-plain-chat.json)

---

## Hermes chat: Ollama prompt-cache test — 2026-11-08

Not a coding round. Hermes (the Signal / Open WebUI assistant) is mostly conversation, so the question was whether `qwen3.8:27b` on Ollama could serve it efficiently, given that rounds 9–10 showed Ollama re-reading the whole context on every Claude Code turn.

**Hermes doesn't use Ollama today.** It runs on Claude Sonnet 5.5; the Mac Studio is only an optional provider (`mac-studio`, `default_model: qwen3.8:27b`). The Ollama log shows no chat requests from Hermes since 2026-10-08. Its September trial on qwen3.8 was ~90 s cold and 20–45 s per turn (`hermes/README.md`), which is why it moved to Sonnet.

**Setup** ([`chat-cache/hermes-cache-bench.py`](chat-cache/hermes-cache-bench.py)): Ollama 0.34.3, `qwen3.8:27b` (nvfp4, Ollama's MLX engine), `/api/chat` with Hermes' `num_ctx` 65536, thinking off, 120-token answers. Each request has a ~11 K-token system block, about the size of Hermes' tool schemas, and is ~15.7–16.4 K tokens in total. There are 6 turns per mode, and every turn's answer is appended to the history. The three modes differ in how the system block changes between turns:

| Mode | Turn 1 | Turns 2–6, wall | Turns 2–6, prefill |
|---|---|---|---|
| **append**: system block identical, conversation only grows | 52.7 s | **0.9–1.8 s** | 0.2 s |
| **tail-edit**: a "memory recall" line at the end of the system block changes every turn | 52.4 s | 26.5 s, then **1.5–2.6 s** | 25.6 s, then 0.6–1.6 s |
| **head-edit**: a timestamp line at the start of the system block changes every turn | 52.8 s | **53.7–55.5 s** | 51.6–53.5 s |

Decode was 43–62 tok/s throughout. Cold prefill is ~305 tok/s, so one full read of a Hermes-sized prompt costs ~52 s. On this engine `prompt_eval_count` reports the whole prompt even when it comes from cache; the prefill time is what shows reuse.

**Findings:**
- **When the prompt only grows, Ollama's cache works.** Follow-up replies start within a second, faster than a cloud model. The Claude Code problem in rounds 9–10 comes from Claude Code rewriting earlier context, not from chat in general.
- **A change near the end costs one slow turn.** The first edit fell back to a checkpoint about halfway through (26 s). After that Ollama resumed just before the changing line, at 1–3 s.
- **A change at the start costs a full re-read on every turn**, ~55 s per reply. A timestamp or memory block at the top of the system prompt would make qwen3.8 on Ollama unusable for Hermes.
- **The first message of each conversation is still ~52 s**, and so is any message after Ollama unloads the model (5 idle minutes by default). Chat traffic is bursty, so this cold read is the main cost.

**Verdict:** qwen3.8 on Ollama is viable for Hermes chat only with two changes. First, keep the model loaded with a long `keep_alive`, so conversations rarely start cold. Second, confirm that Hermes keeps the start of its system prompt fixed between turns. Where Hermes puts Honcho memory was not checked (no cluster API access from the Mac). Its Signal group context is appended to the current message, which is the cheap case. Quality against Sonnet (persona, tool use) was not tested. Raw: [`2026-11-08-hermes-chat-cache-ollama.jsonl`](results/2026-11-08-hermes-chat-cache-ollama.jsonl)

---

## gpt-oss:120b plain chat — 2026-12-12

Not a coding round. Round 10 ruled `gpt-oss:120b` out as a `claude-local` driver; this checks whether it is still useful for ordinary chat, as a model picked in Open WebUI (jax's instance on :8081, 0.13.5).

**Setup** ([`chat-test.py`](chat-test.py)): Ollama 0.40.19, `gpt-oss:120b` (GGUF MXFP4, 65 GB, loaded with a 65536 context), streaming `/api/chat` with the model's defaults — the endpoint Open WebUI calls. The test did not go through Open WebUI itself (no login for it), so Open WebUI's own title/tag/follow-up requests are not in these numbers. 10 cases, 12 turns, one run each. `llama-server` was left asleep (~0.5 GB) instead of stopped with `ai-mem big`; a guard watched its RSS and would have aborted the test had it woken.

**Speed:** 74–76 tok/s decode on every turn. The first request loaded the model in 54 s. Once loaded, the first word of the answer arrived in 1–3 s on most turns (6 s at worst): its thinking phase is short, 150–1,500 characters. No slowdown as the conversation grew — the third turn of a conversation, with 2,881 prompt tokens, took 3.7 s in all.

| Case | Output tokens | Wall | Result |
|---|---|---|---|
| TCP vs UDP for a non-engineer, one paragraph | 182 | 3 s + load | Good, one clear paragraph |
| Word problem (3 apples − 1 + 24, give half away) | 225 | 3.3 s | Correct, 13 |
| 17 × 23 + √1764 | 133 | 2.0 s | Correct, 433 |
| False premise: "first person to walk on Mars?" | 778 | 10.5 s | Correctly said no one has, then added ~400 words of invented programme history |
| Summarize an article in exactly three bullets, state the budget | 344 | 4.9 s | Correct: three bullets, $23 million |
| Email declining a meeting, propose another time | 189 | 2.7 s | Good |
| macOS one-liner for the 5 largest files | 749 | 10.1 s | Command works (`find … -exec du -h {} + \| sort -hr \| head -n 5`); the explanation mislabels a flag |
| JSON only: three largest planets | 292 | 4.1 s | Clean JSON, no prose; Saturn's moon count is out of date (83) |
| Multi-turn 1: "My dog is called Biscuit…" (a statement) | 743 | 10.1 s | 460-word dog-care guide nobody asked for |
| Multi-turn 2: 10 % weight-loss target | 2,145 | 29.6 s | Correct (16.2 kg), buried in a 1,218-word diet plan |
| Multi-turn 3: recall name, age in three years | 114 | 3.7 s | Correct (Biscuit, 7) |
| k3s vs Kubernetes, "about 400 words" | 1,270 | 17.0 s | 674 words, mostly tables; a few wrong specifics (e.g. a "`k3s upgrade` script") |

**Findings:**
- **Fast and correct on what was asked.** Arithmetic, the word problem, the false premise, the summary, recall across turns and JSON-only output were all right, and the short-answer cases finished in 2–5 s.
- **It over-answers.** A one-line statement got a 460-word guide and a percentage question got a 1,218-word plan; "about 400 words" came back as 674. Heavy use of tables and emoji. At 75 tok/s this is what makes a turn slow (30 s for the diet plan), not the model.
- **It invents detail when it elaborates.** The core answers were right, but the long Mars and k3s answers contain confident fabrications. Short answers were reliable; long ones need checking.
- **Memory is the constraint, as in round 10.** 65 GB loaded: it only fits while `llama-server` is asleep or stopped. If someone wakes the coder (~49 GB) while gpt-oss is loaded, the machine swaps.

**Verdict:** usable as an Open WebUI chat model, unlike its coding result. Worth trying with a system prompt that asks for brief answers and no tables unless requested (not tested), and with a small model set as Open WebUI's task model so titles and tags don't queue behind the 120B. Raw: [`2026-12-12-gptoss-plain-chat.json`](results/2026-12-12-gptoss-plain-chat.json)

---

## Related tests (not taskcli rounds)

- **2026-09-23 — agent CLIs on the Raspberry Pi against `qwen3-coder-next` (llama-server :8080):** Goose, Aider and Claude Code through a 7-test plan. → [`rpi-coder-cli/03-test-results.md`](../../rpi-coder-cli/03-test-results.md). Key finding: every harness must be told the real 64 K per-slot context window, or it overflows.
- **2026-09-28 — `huihui-ai/Huihui-Qwen3.8-27B-abliterated` Q8_0 smoke test** (Ollama, not an agent build): ~22 tok/s, correct tool call and follow-up, vision works, no refusals, answers directly with thinking off. Not run through taskcli — plain qwen3.8 already failed round 4, and the abliterated 80B failed round 1. Used as the image prompt-writer in ComfyUI instead.

## Candidates not yet tested

- `Qwen/Qwen3.8-Flash-Next` (2026-08-24, 125B-A6B) — too large: smallest GGUF is 72.5 GB (IQ1_S), Q4 is 111 GB.

---

## Running a round

Harness: [`taskcli-harness/`](taskcli-harness/). Copies of the scripts in `~/projects/taskcli-harness/` on the Mac Studio.

```bash
./run-comparison.sh 3          # 3 builds per model -> comparison-results.json (~13 min round 12, ~35 min round 7, ~1 h round 8, ~2.7 h round 9, ~2.1 h round 10, ~2.7 h round 11, ~4 h older 27B rounds)
./run-chunk.sh 1               # one build per model, archived as chunk-1.json
./acceptance-test.py <dir>     # score one build directory
./check-ollama-release.sh      # has a stable Ollama newer than the baseline landed?
```

`run-taskcli-model.sh` does one build: fresh project dir, isolated `HOME`, 30-min watchdog, then collects Claude Code usage, server throughput and memory/swap samples into `_run-report.txt`. Models are set at the top of `run-comparison.sh`; prefix one with `omlx/` (e.g. `om:omlx/agentworld-oq4`) to run it on oMLX instead of Ollama.

oMLX (round 7): [`omlx/`](omlx/) holds `start-omlx.sh` (start/stop the trial server on 127.0.0.1:8000), the per-model settings, and the two direct benchmarks. The scripts expect to live in `~/projects/omlx-trial/` beside its `.venv` (`uv venv --python 3.12` + the oMLX cp312 wheel from its GitHub release (0.7.0 for rounds 7–10, 0.7.3 for round 11, 0.8.9 from round 12)) and `models/`. The server renames its process to `omlx-server`, so find it by port, not by name. Its unload endpoint wants the model's directory name, not the alias.

Gotchas:

- **Check the Ollama *server* version**, not the client. The daemon is a jax-owned LaunchDaemon; `brew upgrade ollama` swaps the binary but the running server keeps the old build until restarted. `ollama --version` and `/api/version` can disagree — the harness guard reads `/api/version`.
- **Effective agent speed ≪ raw tok/s.** Every turn re-reads the growing context (the coder's round-1 build: 2.65 M input vs 14.9 K output tokens over 73 turns), so context handling matters as much as generation speed.
- **Don't run the direct benchmarks and a build round at the same time.** They share the server (and `prefill-bench.py`/the harness each unload models): round 9's first oMLX build and half its oMLX interleave numbers were void for this.
- On Ollama 0.34.3 and 0.40.15 the harness's server-throughput section prints "no samples found", and a timed-out build has no Claude Code usage report — count turns from the session transcript (`~/.claude/projects/-Users-mdella-projects-taskcli-cmp-<tag>-<n>/`).
- `run-chunk.sh` refers to a `merge-chunks.py` that was never written; chunks have to be merged by hand (each reports `run: 1`).
