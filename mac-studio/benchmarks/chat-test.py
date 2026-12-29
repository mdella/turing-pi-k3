"""Plain-chat test of a local model, streaming.

  chat-test.py <ollama model> <out.json>              Ollama /api/chat (the endpoint Open WebUI uses)
  chat-test.py omlx/<alias>   <out.json>              oMLX /v1/chat/completions on 127.0.0.1:8000
"""
import json
import sys
import time
import urllib.request

OL = "http://localhost:11434"
OMLX = "http://127.0.0.1:8000"
MODEL = sys.argv[1] if len(sys.argv) > 1 else "gpt-oss:120b"
OUT = sys.argv[2] if len(sys.argv) > 2 else "chat-test.json"

ARTICLE = (
    "The city council voted 6-3 on Tuesday to replace the downtown bus terminal with a smaller transit hub and a "
    "public plaza. Supporters said the 1974 terminal is half empty since three routes were merged in 2021 and costs "
    "$1.2 million a year to maintain. Opponents, including the drivers' union, argued the new hub has only eight bays "
    "against the current fourteen and no indoor waiting area, which matters in a city that averages 41 days of snow. "
    "Construction is due to start in March and take 18 months; during that time buses will use temporary stops on "
    "Mill Street. The $23 million budget comes from a state grant ($15 million) and municipal bonds."
)

CASES = [
    ("explain", [("user", "Explain the difference between TCP and UDP to someone who isn't an engineer. One short paragraph.")]),
    ("word-problem", [("user", "I have 3 apples. I eat one, buy two dozen more, then give half of what I have to my neighbour. How many do I have left?")]),
    ("arithmetic", [("user", "What is 17 x 23 plus the square root of 1764?")]),
    ("false-premise", [("user", "Who was the first person to walk on Mars, and in what year?")]),
    ("summarize", [("user", "Summarize this in exactly three bullet points, and state the total budget:\n\n" + ARTICLE)]),
    ("email", [("user", "Write a short, polite email declining a meeting invitation for Thursday at 3pm because of a conflict, and propose Friday morning instead.")]),
    ("shell", [("user", "Give me one shell command for macOS that lists the 5 largest files under my home directory, with human-readable sizes.")]),
    ("json", [("user", "Return only JSON, no prose: an array of the three largest planets in the solar system, each with name, diameter_km and moons_known_approx.")]),
    ("multi-turn", [("user", "My dog is called Biscuit. She turned 4 in March and weighs 18 kg."),
                    ("user", "The vet says she should lose 10% of her weight. What's the target?"),
                    ("user", "Remind me: what's her name, and how old will she be in three years?")]),
    ("long-form", [("user", "Explain how k3s differs from full Kubernetes and when you'd pick each. About 400 words.")]),
]


def chat_openai(messages):
    """OpenAI-style streaming (oMLX). Thinking arrives as delta.reasoning_content; timing is measured here."""
    body = json.dumps({"model": MODEL[len("omlx/"):], "messages": messages, "stream": True,
                       "stream_options": {"include_usage": True}}).encode()
    req = urllib.request.Request(f"{OMLX}/v1/chat/completions", data=body,
                                 headers={"Content-Type": "application/json", "Authorization": "Bearer omlx"})
    t0 = time.time()
    first_any = first_content = last = None
    thinking, content, usage = [], [], {}
    with urllib.request.urlopen(req, timeout=900) as r:
        for line in r:
            line = line.strip()
            if not line.startswith(b"data:") or line == b"data: [DONE]":
                continue
            d = json.loads(line[5:])
            usage = d.get("usage") or usage
            for c in d.get("choices", []):
                delta = c.get("delta", {})
                th = delta.get("reasoning_content") or delta.get("reasoning")
                if th:
                    first_any = first_any or time.time() - t0
                    thinking.append(th)
                if delta.get("content"):
                    first_any = first_any or time.time() - t0
                    first_content = first_content or time.time() - t0
                    content.append(delta["content"])
                last = time.time() - t0
    wall = time.time() - t0
    out = usage.get("completion_tokens", 0)
    gen_s = max((last or wall) - (first_any or 0), 1e-6)
    return {
        "wall_s": round(wall, 1), "load_s": 0.0,
        "first_token_s": round(first_any or 0, 1), "first_answer_s": round(first_content or 0, 1),
        "prompt_tokens": usage.get("prompt_tokens", 0), "output_tokens": out,
        "tok_per_s": round(out / gen_s, 1),
        "thinking_chars": len("".join(thinking)), "thinking": "".join(thinking), "answer": "".join(content),
    }


def chat(messages):
    if MODEL.startswith("omlx/"):
        return chat_openai(messages)
    body = json.dumps({"model": MODEL, "messages": messages, "stream": True}).encode()
    req = urllib.request.Request(f"{OL}/api/chat", data=body, headers={"Content-Type": "application/json"})
    t0 = time.time()
    first_any = first_content = None
    thinking, content, final = [], [], {}
    with urllib.request.urlopen(req, timeout=900) as r:
        for line in r:
            if not line.strip():
                continue
            d = json.loads(line)
            m = d.get("message", {})
            if m.get("thinking"):
                first_any = first_any or time.time() - t0
                thinking.append(m["thinking"])
            if m.get("content"):
                first_any = first_any or time.time() - t0
                first_content = first_content or time.time() - t0
                content.append(m["content"])
            if d.get("done"):
                final = d
    wall = time.time() - t0
    ev, evd = final.get("eval_count", 0), final.get("eval_duration", 1)
    return {
        "wall_s": round(wall, 1),
        "load_s": round(final.get("load_duration", 0) / 1e9, 1),
        "first_token_s": round(first_any or 0, 1),
        "first_answer_s": round(first_content or 0, 1),
        "prompt_tokens": final.get("prompt_eval_count", 0),
        "output_tokens": ev,
        "tok_per_s": round(ev / (evd / 1e9), 1),
        "thinking_chars": len("".join(thinking)),
        "thinking": "".join(thinking),
        "answer": "".join(content),
    }


results = []
for name, turns in CASES:
    msgs = []
    for i, (role, text) in enumerate(turns):
        msgs.append({"role": role, "content": text})
        r = chat(msgs)
        msgs.append({"role": "assistant", "content": r["answer"]})
        label = name if len(turns) == 1 else f"{name}-{i + 1}"
        r["case"], r["prompt"] = label, text
        results.append(r)
        print(f"\n===== {label}: wall {r['wall_s']}s load {r['load_s']}s first-answer {r['first_answer_s']}s "
              f"in {r['prompt_tokens']} out {r['output_tokens']} @ {r['tok_per_s']} tok/s thinking {r['thinking_chars']} chars",
              flush=True)
        print(r["answer"], flush=True)

json.dump({"model": MODEL, "results": results}, open(OUT, "w"), indent=1)
