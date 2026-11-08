"""Hermes-shaped multi-turn chat against Ollama: does the prompt cache survive turn to turn?

~11K-token system/tool block (Hermes sends ~11K tokens of tool schemas), num_ctx 65536, 6 turns.
Modes:
  append    - system block identical every turn, conversation only grows
  tail-edit - a changing "memory" line at the END of the system block each turn
  head-edit - a changing timestamp line at the START of the system block each turn
Reports Ollama's prompt_eval_count and prompt_eval_duration per turn. On qwen3.8's MLX engine the count
includes cache hits, so prefill_s is the signal for cache reuse.

  uv run --python 3.12 --no-project hermes-cache-bench.py qwen3.8:27b ../../../k3s-cluster-notes.md [modes...]
"""
import json, sys, time, urllib.request
from pathlib import Path

URL = "http://127.0.0.1:11434/api/chat"
MODEL = sys.argv[1] if len(sys.argv) > 1 else "qwen3.8:27b"
BLOCK = Path(sys.argv[2]).read_text()[:44_000]
QUESTIONS = ["What is the k3s cluster used for, in two sentences?", "Which node runs GitLab?",
             "What does the Mac Studio provide?", "How is OpenBao unsealed?",
             "Summarise the backup story briefly.", "What should I fix first?"]


def chat(messages):
    body = {"model": MODEL, "messages": messages, "stream": False, "think": False,
            "options": {"num_ctx": 65536, "num_predict": 120}}
    t = time.time()
    d = json.load(urllib.request.urlopen(urllib.request.Request(URL, json.dumps(body).encode(),
                                         {"content-type": "application/json"}), timeout=1800))
    return d, time.time() - t


def run(mode):
    salt = f"{mode}-{time.time_ns()}"
    hist = []
    for i, q in enumerate(QUESTIONS):
        sys_text = f"[session {salt}]\nYou are a helpful assistant. Reference notes:\n{BLOCK}"
        if mode == "tail-edit":
            sys_text += f"\n\nMemory recall for this turn: user prefers short answers (recall #{i})."
        if mode == "head-edit":
            sys_text = f"Current time: 2026-11-08 10:{i:02d}:00\n" + sys_text
        msgs = [{"role": "system", "content": sys_text}] + hist + [{"role": "user", "content": q}]
        d, wall = chat(msgs)
        pe, pd = d.get("prompt_eval_count", 0), d.get("prompt_eval_duration", 0) / 1e9
        ec, ed = d.get("eval_count", 0), d.get("eval_duration", 1) / 1e9
        print(json.dumps({"mode": mode, "turn": i + 1, "wall_s": round(wall, 1),
                          "prompt_processed": pe, "prefill_s": round(pd, 1),
                          "decode_tps": round(ec / ed, 1) if ed else None}), flush=True)
        hist += [{"role": "user", "content": q}, {"role": "assistant", "content": d["message"]["content"]}]


chat([{"role": "user", "content": "hi"}])  # load the model with num_ctx 65536
for m in sys.argv[3:] or ["append", "tail-edit", "head-edit"]:
    run(m)
