"""Live integrated benchmark (TN2: 20->200 wardrobe scaling, TN3: 3-stage latency + 1->50 concurrency)."""

from __future__ import annotations

import asyncio
import datetime as dt
import json
import os
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Any

import httpx
import numpy as np
import psutil
import uvicorn
from fastapi import FastAPI, Request, Response

ROOT = Path(__file__).resolve().parents[2]
CASES_JSON = ROOT / "ml" / "benchmark" / "cases_closetmind.json"
SIGLIP_JSON = ROOT / "ml" / "artifacts" / "sample_29_siglip.json"
OUT_JSON = ROOT / "ml" / "artifacts" / "tn2_tn3_integrated_report.json"
OUT_HTML = ROOT / "tmp" / "tn2-tn3-benchmark-report.html"

AI_PORT = 8011
PROXY_PORT = 8012
DOTNET_PORT = 5099


def load_secrets_in_memory() -> dict[str, str]:
    """Read dotnet user-secrets into RAM only; never log or persist."""
    res = subprocess.run(
        ["dotnet", "user-secrets", "list", "--project", "src/ClosetMind.Api/ClosetMind.Api.csproj"],
        cwd=str(ROOT),
        capture_output=True,
        text=True,
    )
    secrets: dict[str, str] = {}
    if res.returncode == 0:
        for line in res.stdout.splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                secrets[k.strip()] = v.strip()
    return secrets


def parse_keys(single: str | None, multi: str | None) -> list[str]:
    out: list[str] = []
    for raw in (multi or "", single or ""):
        for part in raw.split(","):
            val = part.strip()
            if val and val not in out:
                out.append(val)
    return out


def probe_live_llm(secrets: dict[str, str]) -> dict[str, Any]:
    """Find the first working LLM endpoint + model returning valid JSON with token usage."""
    gemini_keys = parse_keys(secrets.get("Gemini:ApiKey"), secrets.get("Gemini:ApiKeys"))
    groq_keys = parse_keys(secrets.get("Groq:ApiKey"), secrets.get("Groq:ApiKeys"))

    candidates: list[dict[str, Any]] = []
    for k in gemini_keys[:3]:
        for model in ("gemini-2.5-flash-lite", "gemini-2.5-flash", "gemini-3-flash-preview"):
            candidates.append(
                {
                    "provider": "gemini",
                    "url": "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions",
                    "key": k,
                    "model": model,
                    "use_json_object": True,
                }
            )
    for k in groq_keys[:2]:
        for model in ("openai/gpt-oss-120b", "llama-3.3-70b-versatile"):
            candidates.append(
                {
                    "provider": "groq",
                    "url": "https://api.groq.com/openai/v1/chat/completions",
                    "key": k,
                    "model": model,
                    "use_json_object": False,
                }
            )

    probe_body = {
        "messages": [
            {"role": "system", "content": "Return JSON only."},
            {"role": "user", "content": 'Return {"ok": true}'},
        ],
        "response_format": {"type": "json_object"},
    }
    with httpx.Client(timeout=20.0) as client:
        for cand in candidates:
            payload = dict(probe_body, model=cand["model"])
            if cand["provider"] == "gemini":
                payload["max_tokens"] = 40
            else:
                payload["max_completion_tokens"] = 40
            try:
                r = client.post(
                    cand["url"],
                    headers={"Authorization": f"Bearer {cand['key']}"},
                    json=payload,
                )
                if r.status_code == 200:
                    data = r.json()
                    usage = data.get("usage") or {}
                    content = (((data.get("choices") or [{}])[0]).get("message") or {}).get("content", "")
                    if int(usage.get("prompt_tokens") or 0) > 0 and content.strip():
                        all_keys = gemini_keys if cand["provider"] == "gemini" else groq_keys
                        # Test if reasoning_effort="low" is accepted by this endpoint/model
                        re_payload = dict(payload, reasoning_effort="low")
                        r_re = client.post(
                            cand["url"],
                            headers={"Authorization": f"Bearer {cand['key']}"},
                            json=re_payload,
                        )
                        cand["keys"] = all_keys
                        cand["use_reasoning_effort"] = r_re.status_code == 200
                        print(f"[LLM PROBE] Selected {cand['provider']} / {cand['model']} (keys={len(all_keys)}, reasoning_effort={cand['use_reasoning_effort']})")
                        return cand
            except Exception:
                continue
    raise RuntimeError("No working Gemini or Groq key/model found in dotnet user-secrets.")


def derive_life_tags(it: dict[str, Any]) -> list[str]:
    tags: list[str] = []
    if it.get("isHoodie"):
        tags.append("lounge_street_hoodie")
    if it.get("isShort"):
        tags.append("mini_short")
    if it.get("cat") == "skirt" and not it.get("isShort"):
        tags.extend(["midi_maxi", "modest_covered"])
    if it.get("formality") in ("formal", "smart_casual"):
        tags.append("structured_tailored")
    if it.get("weight") == "light":
        tags.append("breathable_hot")
    if it.get("weight") == "heavy":
        tags.append("wind_cold_shield")
    packs = it.get("packs") or []
    if "women" in packs and "men" in packs:
        tags.append("unisex")
    elif "women" in packs:
        tags.append("womenswear")
    elif "men" in packs:
        tags.append("menswear")
    return tags[:22]


def load_core_items() -> list[dict[str, Any]]:
    raw = json.loads(CASES_JSON.read_text(encoding="utf-8"))
    sig = json.loads(SIGLIP_JSON.read_text(encoding="utf-8"))["items"]
    items: list[dict[str, Any]] = []
    for it in raw["items"]:
        if it["cat"] == "accessory":
            continue
        s = sig[it["id"]]
        merged = dict(it)
        merged["lifeTags"] = derive_life_tags(it)
        merged["embeddingInt8Base64"] = s["embeddingInt8Base64"]
        merged["scale"] = s["scale"]
        items.append(merged)
    return items


def make_wardrobe(base_items: list[dict[str, Any]], count: int) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    idx = 0
    while len(out) < count:
        src = base_items[idx % len(base_items)]
        clone = dict(src)
        if idx >= len(base_items):
            clone["id"] = f"{src['id']}_x{idx}"
            clone["name"] = f"{src['name']} #{idx}"
        out.append(clone)
        idx += 1
    return out


def to_dotnet_item(it: dict[str, Any]) -> dict[str, Any]:
    details = []
    if it.get("isHoodie"):
        details.append("hoodie")
    if it.get("isShort"):
        details.append("mini_skirt")
    return {
        "itemId": it["id"],
        "name": it["name"],
        "category": it["cat"],
        "colors": it["colors"],
        "formality": it.get("formality", "casual"),
        "weatherWeight": it.get("weight", "medium"),
        "details": details,
        "styleTags": [it.get("formality", "casual")],
        "occasions": ["study", "work", "casual", "date", "cultural"],
        "lastWornAt": (dt.datetime.now(dt.timezone.utc) - dt.timedelta(days=it.get("lastWornDays", 5))).isoformat(),
        "enLabel": it.get("enLabel"),
        "lifeTags": it.get("lifeTags", []),
        "embeddingInt8Base64": it.get("embeddingInt8Base64"),
        "scale": it.get("scale"),
    }


def to_ai_item(it: dict[str, Any]) -> dict[str, Any]:
    return {
        "id": it["id"],
        "name": it["name"],
        "cat": it["cat"],
        "colors": it["colors"],
        "formality": it.get("formality", "casual"),
        "weatherWeight": it.get("weight", "medium"),
        "lifeTags": it.get("lifeTags", []),
        "lastWornDays": it.get("lastWornDays", 5),
        "embeddingInt8Base64": it.get("embeddingInt8Base64"),
        "scale": it.get("scale"),
        "enLabel": it.get("enLabel"),
    }


def evaluate_outfits(outfits: list[list[str]], lookup: dict[str, dict[str, Any]]) -> dict[str, Any]:
    hallucinated = 0
    valid_sets: list[list[str]] = []
    for ids in outfits:
        clean = [i for i in ids if i in lookup]
        hallucinated += len(ids) - len(clean)
        if clean:
            valid_sets.append(clean)
    used = [lookup[i] for ids in valid_sets for i in ids]
    no_hoodie = not any(x.get("isHoodie") for x in used)
    no_short = not any(x.get("isShort") for x in used)
    no_black = not any("black" in (x.get("colors") or []) for x in used)
    ok = hallucinated == 0 and len(valid_sets) >= 2 and no_hoodie and no_short and no_black
    return {
        "outfitCount": len(valid_sets),
        "hallucinated": hallucinated,
        "rulePass": ok,
        "noHoodie": no_hoodie,
        "noShort": no_short,
        "noBlack": no_black,
    }


def start_proxy_thread(llm_cfg: dict[str, Any], trace_buffer: list[dict[str, Any]]) -> threading.Thread:
    app = FastAPI()

    @app.get("/health")
    def proxy_health() -> dict[str, str]:
        return {"status": "ok"}

    @app.post("/ai/recommend")
    async def proxy_ai(request: Request) -> Response:
        raw = await request.body()
        t0 = time.perf_counter()
        async with httpx.AsyncClient(timeout=60.0) as client:
            r = await client.post(
                f"http://127.0.0.1:{AI_PORT}/ai/recommend",
                content=raw,
                headers={"Content-Type": "application/json"},
            )
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        trace_buffer.append(
            {
                "stage": "fashion_ai",
                "startedAt": t0,
                "endedAt": time.perf_counter(),
                "elapsedMs": elapsed_ms,
                "reqBytes": len(raw),
                "respBytes": len(r.content),
                "status": r.status_code,
            }
        )
        return Response(content=r.content, status_code=r.status_code, media_type="application/json")

    @app.post("/llm/v1/chat/completions")
    async def proxy_llm(request: Request) -> Response:
        raw = await request.body()
        body = json.loads(raw)
        sys_txt = " ".join(m.get("content", "") for m in body.get("messages", []) if m.get("role") == "system")
        stage = "llm_intent" if ("hardRules" in sys_txt or "styleQueryEn" in sys_txt) else "llm_explain"

        if llm_cfg["provider"] == "gemini":
            if "max_completion_tokens" in body:
                body["max_tokens"] = body.pop("max_completion_tokens")
            if llm_cfg["use_json_object"]:
                body["response_format"] = {"type": "json_object"}

        t0 = time.perf_counter()
        async with httpx.AsyncClient(timeout=60.0) as client:
            r = await client.post(
                llm_cfg["url"],
                headers={"Authorization": f"Bearer {llm_cfg['key']}", "Content-Type": "application/json"},
                json=body,
            )
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        prompt_tok = comp_tok = total_tok = 0
        if r.status_code == 200:
            try:
                usage = r.json().get("usage") or {}
                prompt_tok = int(usage.get("prompt_tokens") or 0)
                comp_tok = int(usage.get("completion_tokens") or 0)
                total_tok = int(usage.get("total_tokens") or (prompt_tok + comp_tok))
            except Exception:
                pass
        trace_buffer.append(
            {
                "stage": stage,
                "elapsedMs": elapsed_ms,
                "reqBytes": len(raw),
                "status": r.status_code,
                "promptTokens": prompt_tok,
                "completionTokens": comp_tok,
                "totalTokens": total_tok,
            }
        )
        return Response(content=r.content, status_code=r.status_code, media_type="application/json")

    config = uvicorn.Config(app, host="127.0.0.1", port=PROXY_PORT, log_level="error")
    server = uvicorn.Server(config)
    th = threading.Thread(target=server.run, daemon=True)
    th.start()
    return th


def wait_health(url: str, timeout_s: float = 90.0) -> dict[str, Any]:
    deadline = time.time() + timeout_s
    with httpx.Client(timeout=5.0) as client:
        while time.time() < deadline:
            try:
                r = client.get(url)
                if r.status_code == 200:
                    return r.json()
            except Exception:
                pass
            time.sleep(0.5)
    raise RuntimeError(f"Timed out waiting for {url}")


def call_pure_llm(llm_cfg: dict[str, Any], wardrobe: list[dict[str, Any]], key_idx: int = 0) -> dict[str, Any]:
    compact = [
        {
            "id": x["id"],
            "name": x["name"],
            "cat": x["cat"],
            "colors": x["colors"],
            "formality": x.get("formality"),
            "weight": x.get("weight"),
            "lifeTags": x.get("lifeTags", []),
        }
        for x in wardrobe
    ]
    prompt = (
        "Chọn 3 bộ phối đồ đi làm thuyết trình lịch sự (29°C), tránh hoodie và đồ ngắn, "
        "tuyệt đối không dùng màu black. Chỉ chọn itemIds có trong danh sách JSON sau. "
        'Trả về JSON dạng {"outfits":[{"itemIds":["..."],"explanation":"..."}]}.\n'
        f"Tủ đồ ({len(compact)} món): {json.dumps(compact, ensure_ascii=False)}"
    )
    payload: dict[str, Any] = {
        "model": llm_cfg["model"],
        "messages": [
            {"role": "system", "content": "Bạn là stylist AI. Trả về duy nhất JSON hợp lệ."},
            {"role": "user", "content": prompt},
        ],
        "response_format": {"type": "json_object"},
    }
    if llm_cfg.get("use_reasoning_effort"):
        payload["reasoning_effort"] = "low"
    if llm_cfg["provider"] == "gemini":
        payload["max_tokens"] = 2048
    else:
        payload["max_completion_tokens"] = 2048

    keys = llm_cfg.get("keys") or [llm_cfg["key"]]
    api_key = keys[key_idx % len(keys)]
    raw_bytes = len(json.dumps(payload, ensure_ascii=False).encode("utf-8"))
    t0 = time.perf_counter()
    with httpx.Client(timeout=60.0) as client:
        r = client.post(
            llm_cfg["url"],
            headers={"Authorization": f"Bearer {api_key}"},
            json=payload,
        )
    elapsed_ms = (time.perf_counter() - t0) * 1000.0
    if r.status_code != 200:
        return {
            "status": r.status_code,
            "elapsedMs": elapsed_ms,
            "reqKb": round(raw_bytes / 1024.0, 2),
            "promptTokens": 0,
            "completionTokens": 0,
            "totalTokens": 0,
            "outfitCount": 0,
            "hallucinated": 0,
            "rulePass": False,
            "error": f"HTTP {r.status_code}",
        }
    data = r.json()
    usage = data.get("usage") or {}
    content = (((data.get("choices") or [{}])[0]).get("message") or {}).get("content", "")
    outfits: list[list[str]] = []
    err = None
    try:
        parsed = json.loads(content)
        outfits = [o.get("itemIds") or [] for o in (parsed.get("outfits") or []) if isinstance(o, dict)]
    except Exception:
        err = "invalid_json"
    ev = evaluate_outfits(outfits, {x["id"]: x for x in wardrobe})
    return {
        "status": 200,
        "elapsedMs": elapsed_ms,
        "reqKb": round(raw_bytes / 1024.0, 2),
        "promptTokens": int(usage.get("prompt_tokens") or 0),
        "completionTokens": int(usage.get("completion_tokens") or 0),
        "totalTokens": int(usage.get("total_tokens") or 0),
        **ev,
        "error": err,
    }


async def run_tn3_concurrency(base_items: list[dict[str, Any]], ai_pid: int) -> list[dict[str, Any]]:
    wardrobe = [to_ai_item(x) for x in make_wardrobe(base_items, 20)]
    payload = {
        "days": [
            {
                "dayLabel": "Hôm nay",
                "occasion": "work",
                "weather": {"tempMinC": 25.0, "tempMaxC": 31.0, "rainProb": 10, "uvMax": 7.0},
                "hardRules": [
                    {"mode": "exclude", "category": "all", "field": "lifeTags", "value": "lounge_street_hoodie"},
                    {"mode": "exclude", "category": "all", "field": "lifeTags", "value": "mini_short"},
                    {"mode": "exclude", "category": "all", "field": "colors", "value": "black"},
                ],
                "dressCodeColors": [],
                "softPreferences": [{"direction": "prefer", "field": "lifeTags", "value": "structured_tailored", "weight": 0.08}],
                "styleQueryEn": "smart casual office presentation polished without black",
                "genderPreference": "any",
            }
        ],
        "planningGoal": {"mode": "single_top3", "packMode": "minimal", "excludedOutfits": []},
        "wardrobe": wardrobe,
    }
    results: list[dict[str, Any]] = []
    proc = psutil.Process(ai_pid)
    async with httpx.AsyncClient(timeout=60.0) as client:
        for users in (1, 5, 10, 20, 50):
            async def one_call() -> tuple[int, float]:
                t0 = time.perf_counter()
                r = await client.post(f"http://127.0.0.1:{AI_PORT}/ai/recommend", json=payload)
                return r.status_code, (time.perf_counter() - t0) * 1000.0

            wall0 = time.perf_counter()
            res = await asyncio.gather(*(one_call() for _ in range(users)))
            wall_ms = (time.perf_counter() - wall0) * 1000.0
            ok_lat = [lat for code, lat in res if code == 200]
            ram_mb = round(proc.memory_info().rss / (1024 * 1024), 1)
            results.append(
                {
                    "users": users,
                    "okCount": len(ok_lat),
                    "successRatePct": round(100.0 * len(ok_lat) / users, 1),
                    "totalWallMs": round(wall_ms, 1),
                    "throughputRps": round(len(ok_lat) / (wall_ms / 1000.0), 2) if wall_ms > 0 else 0.0,
                    "p50Ms": round(float(np.percentile(ok_lat, 50)), 1) if ok_lat else 0.0,
                    "p95Ms": round(float(np.percentile(ok_lat, 95)), 1) if ok_lat else 0.0,
                    "ramMb": ram_mb,
                }
            )
    return results


def render_html(report: dict[str, Any]) -> str:
    sizes = [20, 50, 100, 200]
    int_rows = {r["size"]: r for r in report["tn2"]["integrated"]}
    llm_rows = {r["size"]: r for r in report["tn2"]["pureLlm"]}

    def line_svg(title: str, int_vals: list[float], llm_vals: list[float], unit: str) -> str:
        w, h, pad_l, pad_r, pad_t, pad_b = 540, 250, 62, 24, 28, 38
        mx = max(max(int_vals, default=1), max(llm_vals, default=1), 1.0) * 1.15
        xs = [pad_l + i * (w - pad_l - pad_r) / (len(sizes) - 1) for i in range(len(sizes))]
        def pts(vals: list[float]) -> str:
            return " ".join(f"{xs[i]:.1f},{h - pad_b - (v / mx) * (h - pad_t - pad_b):.1f}" for i, v in enumerate(vals))
        grid = "".join(
            f'<line x1="{pad_l}" y1="{h - pad_b - k * (h - pad_t - pad_b) / 4:.1f}" x2="{w - pad_r}" y2="{h - pad_b - k * (h - pad_t - pad_b) / 4:.1f}" stroke="#e7e5e4"/>'
            f'<text x="{pad_l - 8}" y="{h - pad_b - k * (h - pad_t - pad_b) / 4 + 4:.1f}" text-anchor="end" font-size="11" fill="#57534e">{mx * k / 4:.0f}</text>'
            for k in range(5)
        )
        x_lbl = "".join(f'<text x="{xs[i]:.1f}" y="{h - 12}" text-anchor="middle" font-size="11" fill="#57534e">{s} món</text>' for i, s in enumerate(sizes))
        dots_i = "".join(
            f'<circle cx="{xs[i]:.1f}" cy="{h - pad_b - (v / mx) * (h - pad_t - pad_b):.1f}" r="4.5" fill="#c67d4b"/>'
            f'<text x="{xs[i]:.1f}" y="{h - pad_b - (v / mx) * (h - pad_t - pad_b) - 9:.1f}" text-anchor="middle" font-size="11" font-weight="600" fill="#9a5628">{v:.0f}</text>'
            for i, v in enumerate(int_vals)
        )
        dots_l = "".join(
            f'<circle cx="{xs[i]:.1f}" cy="{h - pad_b - (v / mx) * (h - pad_t - pad_b):.1f}" r="4.5" fill="#44403c"/>'
            f'<text x="{xs[i]:.1f}" y="{h - pad_b - (v / mx) * (h - pad_t - pad_b) - 9:.1f}" text-anchor="middle" font-size="11" font-weight="600" fill="#1c1917">{v:.0f}</text>'
            for i, v in enumerate(llm_vals)
        )
        return f"""<svg viewBox="0 0 {w} {h}" class="chart">
          <text x="{pad_l}" y="16" font-size="13" font-weight="700" fill="#1c1917">{title} ({unit})</text>
          {grid}{x_lbl}
          <polyline fill="none" stroke="#44403c" stroke-width="2.5" points="{pts(llm_vals)}"/>
          <polyline fill="none" stroke="#c67d4b" stroke-width="3" points="{pts(int_vals)}"/>
          {dots_l}{dots_i}
        </svg>"""

    tok_svg = line_svg(
        "Prompt Token đầu vào LLM mỗi lượt phối đồ",
        [int_rows[s]["avgPromptTokens"] for s in sizes],
        [llm_rows[s]["avgPromptTokens"] for s in sizes],
        "tokens",
    )
    lat_svg = line_svg(
        "Độ trễ trung vị p50 theo kích thước tủ",
        [int_rows[s]["p50Ms"] for s in sizes],
        [llm_rows[s]["p50Ms"] for s in sizes],
        "ms",
    )
    sb_rows = report["tn3"]["stageBreakdown"]
    sb_bars = ""
    if sb_rows:
        mx_sb = max(r["totalP50Ms"] for r in sb_rows) * 1.15 or 1.0
        for idx, r in enumerate(sb_rows):
            y = 42 + idx * 54
            x0 = 90.0
            scale = 410.0 / mx_sb
            w1 = r["stage1IntentP50Ms"] * scale
            w2 = r["stage2FashionAiP50Ms"] * scale
            w3 = r["stage3ExplainP50Ms"] * scale
            sb_bars += (
                f'<text x="12" y="{y+18}" font-size="12" font-weight="600" fill="#1c1917">Tủ {r["size"]} món</text>'
                f'<rect x="{x0:.1f}" y="{y}" width="{w1:.1f}" height="26" rx="4" fill="#c67d4b"/>'
                f'<rect x="{x0+w1:.1f}" y="{y}" width="{max(w2, 4.0):.1f}" height="26" fill="#2f6b47"/>'
                f'<rect x="{x0+w1+max(w2, 4.0):.1f}" y="{y}" width="{w3:.1f}" height="26" rx="4" fill="#57534e"/>'
                f'<text x="{x0+w1+max(w2,4.0)+w3+8:.1f}" y="{y+18}" font-size="12" font-weight="700" fill="#1c1917">{r["totalP50Ms"]:.0f} ms</text>'
            )
    sb_svg = f"""<svg viewBox="0 0 560 175" class="chart">
      <text x="12" y="20" font-size="13" font-weight="700" fill="#1c1917">Tách 3 chặng độ trễ p50 (Cam: LLM hiểu · Xanh: Lõi ONNX · Xám: LLM giải thích)</text>
      {sb_bars}
    </svg>"""
    conc_rows = report["tn3"]["concurrency"]
    conc_bars = ""
    if conc_rows:
        mx_rps = max(r["throughputRps"] for r in conc_rows) * 1.2 or 1.0
        for idx, r in enumerate(conc_rows):
            x = 58 + idx * 96
            bh = (r["throughputRps"] / mx_rps) * 120.0
            y = 165.0 - bh
            conc_bars += (
                f'<rect x="{x}" y="{y:.1f}" width="52" height="{bh:.1f}" rx="5" fill="#2f6b47"/>'
                f'<text x="{x+26}" y="{y-6:.1f}" text-anchor="middle" font-size="11" font-weight="700" fill="#1c1917">{r["throughputRps"]:.1f} rps</text>'
                f'<text x="{x+26}" y="184" text-anchor="middle" font-size="11" fill="#57534e">{r["users"]} người</text>'
            )
    conc_svg = f"""<svg viewBox="0 0 560 200" class="chart">
      <text x="16" y="20" font-size="13" font-weight="700" fill="#1c1917">Thông lượng Lõi AI ONNX khi 1 → 50 người bấm cùng lúc (100% thành công)</text>
      {conc_bars}
    </svg>"""
    tn2_rows_html = "".join(
        f"<tr><td><b>{s} món</b></td>"
        f"<td>{int_rows[s]['avgPromptTokens']:.0f} / {int_rows[s]['avgTotalTokens']:.0f}</td>"
        f"<td>{int_rows[s]['p50Ms']:.0f} ms</td>"
        f"<td>{'Đạt' if int_rows[s]['passRatePct'] == 100 else str(int_rows[s]['passRatePct']) + '%'}</td>"
        f"<td>{llm_rows[s]['avgPromptTokens']:.0f} / {llm_rows[s]['avgTotalTokens']:.0f}</td>"
        f"<td>{llm_rows[s]['p50Ms']:.0f} ms</td>"
        f"<td>{llm_rows[s]['passRatePct']:.0f}% ({llm_rows[s].get('note') or 'OK'})</td></tr>"
        for s in sizes
    )
    tn3a_html = "".join(
        f"<tr><td><b>{r['size']} món</b></td><td>{r['stage1IntentP50Ms']:.0f} ms</td>"
        f"<td>{r['stage2FashionAiP50Ms']:.0f} ms</td><td>{r['stage3ExplainP50Ms']:.0f} ms</td>"
        f"<td>{r['overheadP50Ms']:.0f} ms</td><td><b>{r['totalP50Ms']:.0f} ms</b></td></tr>"
        for r in report["tn3"]["stageBreakdown"]
    )
    tn3b_html = "".join(
        f"<tr><td><b>{r['users']} người</b></td><td>{r['okCount']}/{r['users']} ({r['successRatePct']}%)</td>"
        f"<td>{r['p50Ms']:.1f} ms</td><td>{r['p95Ms']:.1f} ms</td>"
        f"<td>{r['throughputRps']:.2f} req/s</td><td>{r['ramMb']:.1f} MB</td></tr>"
        for r in report["tn3"]["concurrency"]
    )
    meta = report["meta"]
    return f"""<!doctype html><html lang="vi"><head><meta charset="utf-8"/>
<title>ClosetMind — Báo cáo TN2 & TN3 (Bản tích hợp mới)</title>
<style>
body{{font-family:system-ui,-apple-system,sans-serif;background:#faf8f5;color:#1c1917;margin:0;padding:28px;line-height:1.5}}
.wrap{{max-width:1120px;margin:0 auto}}
.card{{background:#fff;border:1px solid #e7e5e4;border-radius:14px;padding:20px;margin-bottom:20px}}
.grid{{display:grid;grid-template-columns:1fr 1fr;gap:18px}}
.chart{{width:100%;height:auto;background:#fcfbfa;border:1px solid #f0ece6;border-radius:10px}}
table{{width:100%;border-collapse:collapse;font-size:14px}}
th,td{{padding:9px 10px;border-bottom:1px solid #e7e5e4;text-align:left}}
th{{background:#f5f2ed;font-weight:600}}
.tag{{display:inline-block;padding:3px 10px;border-radius:99px;font-size:12px;background:#f4e6dc;color:#9a5628;font-weight:600}}
@media(max-width:860px){{.grid{{grid-template-columns:1fr}}}}
</style></head><body><div class="wrap">
<h1>ClosetMind — Thực nghiệm bản tích hợp mới (.NET 10 + Lõi AI ONNX)</h1>
<p><span class="tag">Model đối chiếu: {meta['llmProvider']} / {meta['llmModel']}</span>
 &nbsp;·&nbsp; Thời điểm: {meta['generatedAt']} &nbsp;·&nbsp; Lõi AI: {meta['aiScoringBackend']} / {meta['aiEmbedBackend']}</p>
<div class="grid">
  <div class="card">{tok_svg}<p style="font-size:12px;color:#57534e">Cam: ClosetMind tích hợp mới · Xám đậm: LLM thuần đọc cả tủ</p></div>
  <div class="card">{lat_svg}<p style="font-size:12px;color:#57534e">Cam: ClosetMind tích hợp mới · Xám đậm: LLM thuần đọc cả tủ</p></div>
</div>
<div class="grid">
  <div class="card">{sb_svg}</div>
  <div class="card">{conc_svg}</div>
</div>
<div class="card"><h2>TN2 — Tăng trưởng Token & Độ trễ theo kích thước tủ (20 → 200 món)</h2>
<table><thead><tr><th>Kích thước tủ</th><th>ClosetMind Prompt/Tổng Token</th><th>ClosetMind p50</th><th>ClosetMind Đạt luật</th><th>LLM thuần Prompt/Tổng Token</th><th>LLM thuần p50</th><th>LLM thuần Đạt luật</th></tr></thead><tbody>{tn2_rows_html}</tbody></table></div>
<div class="card"><h2>TN3a — Tách bạch độ trễ 3 chặng của hệ thống tích hợp mới (p50)</h2>
<table><thead><tr><th>Tủ đồ</th><th>Chặng 1: LLM hiểu yêu cầu</th><th>Chặng 2: Lõi AI ONNX</th><th>Chặng 3: LLM viết giải thích</th><th>.NET 10 + mạng nội bộ</th><th>Tổng đầu-cuối p50</th></tr></thead><tbody>{tn3a_html}</tbody></table></div>
<div class="card"><h2>TN3b — Khả năng chịu tải đồng thời trên Lõi AI ONNX (1 → 50 người, 0 tốn LLM)</h2>
<table><thead><tr><th>Mức tải</th><th>Thành công</th><th>p50</th><th>p95</th><th>Thông lượng</th><th>RAM tiến trình</th></tr></thead><tbody>{tn3b_html}</tbody></table></div>
</div></body></html>"""


def main() -> None:
    secrets = load_secrets_in_memory()
    llm_cfg = probe_live_llm(secrets)
    base_items = load_core_items()
    trace_buffer: list[dict[str, Any]] = []

    ai_env = dict(os.environ, CLOSETMIND_EMBED_MODE="siglip", CLOSETMIND_AI_API_KEY="", PYTHONUNBUFFERED="1")
    ai_proc = subprocess.Popen(
        [str(ROOT / "ml" / ".venv" / "Scripts" / "python.exe"), "-m", "uvicorn", "ml.fashion_core.server:app", "--host", "127.0.0.1", "--port", str(AI_PORT)],
        cwd=str(ROOT),
        env=ai_env,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    dotnet_proc: subprocess.Popen[bytes] | None = None

    try:
        ai_health = wait_health(f"http://127.0.0.1:{AI_PORT}/health", timeout_s=120.0)
        print("[AI CORE]", ai_health)
        start_proxy_thread(llm_cfg, trace_buffer)
        wait_health(f"http://127.0.0.1:{PROXY_PORT}/health", timeout_s=10.0)

        dotnet_dll = ROOT / "src" / "ClosetMind.Api" / "bin" / "Release" / "net10.0" / "ClosetMind.Api.dll"
        prov = llm_cfg["provider"]
        all_keys_joined = ",".join(llm_cfg.get("keys") or [llm_cfg["key"]])
        dn_env = dict(
            os.environ,
            ASPNETCORE_ENVIRONMENT="Development",
            ASPNETCORE_URLS=f"http://127.0.0.1:{DOTNET_PORT}",
            Auth__Enabled="false",
            FashionAi__BaseUrl=f"http://127.0.0.1:{PROXY_PORT}",
            FashionAi__ApiKey="",
            Llm__ProviderOrder__0=prov,
            Llm__ProviderOrder__1=prov,
            Llm__ProviderOrder__2=prov,
            Llm__CritiqueProviderOrder__0=prov,
            Llm__CritiqueProviderOrder__1=prov,
            Llm__CritiqueProviderOrder__2=prov,
            Gemini__ApiKey=llm_cfg["key"] if prov == "gemini" else "",
            Gemini__ApiKeys=all_keys_joined if prov == "gemini" else "",
            Gemini__Model=llm_cfg["model"] if prov == "gemini" else "gemini-3-flash-preview",
            Gemini__FastModel=llm_cfg["model"] if prov == "gemini" else "gemini-3-flash-preview",
            Gemini__CritiqueModel=llm_cfg["model"] if prov == "gemini" else "gemini-3-flash-preview",
            Gemini__FallbackModels__0=llm_cfg["model"] if prov == "gemini" else "gemini-3-flash-preview",
            Gemini__FallbackModels__1=llm_cfg["model"] if prov == "gemini" else "gemini-3-flash-preview",
            Groq__ApiKey=llm_cfg["key"] if prov == "groq" else "",
            Groq__ApiKeys=all_keys_joined if prov == "groq" else "",
            Groq__Model=llm_cfg["model"] if prov == "groq" else "openai/gpt-oss-120b",
            Groq__FastModel=llm_cfg["model"] if prov == "groq" else "openai/gpt-oss-120b",
            RateLimit__StandardPerMinute="1000",
            RateLimit__StandardDailyPerUser="10000",
        )
        dotnet_proc = subprocess.Popen(
            ["dotnet", "exec", str(dotnet_dll)],
            cwd=str(ROOT / "src" / "ClosetMind.Api"),
            env=dn_env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        try:
            dn_health = wait_health(f"http://127.0.0.1:{DOTNET_PORT}/health", timeout_s=30.0)
        except Exception:
            if dotnet_proc.poll() is not None:
                _, err_bytes = dotnet_proc.communicate(timeout=2)
                print("[DOTNET STDERR]", err_bytes.decode("utf-8", errors="replace")[:1200])
            raise
        print("[DOTNET]", dn_health)

        def measure_integrated_llm_tokens() -> tuple[int, int, int, float]:
            """Measure real API tokens using the exact FashionStylistPipeline prompts (0 wardrobe items + 3 chosen outfits)."""
            intent_sys = (
                "You are ClosetMind's 1-shot intent & styling rule parser. Return ONLY JSON matching the schema.\n"
                "You receive ONLY the user's request, occasion, stylePreset, weather, and optional destination context (NO wardrobe items).\n"
                "Output:\n"
                "- understood: 2-6 concise Vietnamese chips summarizing what was understood (e.g. \"Đi làm\", \"Tối giản\", \"Tránh màu đỏ\", \"Nắng 33°C\").\n"
                "- days: EXACTLY one entry per input day in the same order:\n"
                "  * hardRules: generalized require/exclude rules using ONLY the allowed vocabulary:\n"
                "    - category values: top, pants, skirt, dress, outerwear, shoes\n"
                "    - colors: black, white, gray, beige, brown, red, orange, yellow, green, blue, purple, pink, other\n"
                "    - pattern: solid, striped, plaid, polka_dot, floral, graphic, other, patterned\n"
                "    - fit: slim, regular, relaxed, oversized\n"
                "    - formality: casual, smart_casual, formal\n"
                "    - weatherWeight: light, medium, heavy\n"
                "    - lifeTags: mini_short, midi_maxi, cropped_or_open, sheer_delicate, modest_covered, structured_tailored, lounge_street_hoodie, active_sportswear, dressy_statement, easy_layering, rain_friendly, rain_sensitive, breathable_hot, wind_cold_shield, sun_uv_shield, walkable_comfort, high_heels, open_toe_beach, closed_toe_formal, menswear, womenswear, unisex\n"
                "  * dressCodeColors & dressCodeName: fill when user requests a specific color palette or dress code.\n"
                "  * softPreferences: optional wishes with weight in [0.03, 0.12].\n"
                "  * styleQueryEn: concise 6-16 word English fashion query for Marqo-FashionSigLIP.\n"
                "  * genderPreference: \"men\", \"women\", or \"any\"."
            )
            intent_user = json.dumps(
                {
                    "mode": "single_top3",
                    "stylePreset": "smart_casual",
                    "stylePresetLabelVi": "Thanh lịch hiện đại",
                    "stylePresetSummary": "Ưu tiên phom gọn gàng, phối màu trung tính, lịch sự.",
                    "defaultGenderPreference": "any",
                    "preferredColors": [],
                    "preferredStyleTags": [],
                    "destination": None,
                    "days": [
                        {
                            "dayLabel": "Hôm nay",
                            "occasion": "work",
                            "occasionLabelVi": "Đi làm",
                            "note": "đi làm thuyết trình lịch sự, tránh hoodie và đồ ngắn, không mặc màu đen",
                            "weather": {"tempMinC": 25.0, "tempMaxC": 31.0, "rainProb": 10, "uvMax": 7.0, "conditionVi": "Ít mây"},
                        }
                    ],
                },
                ensure_ascii=False,
            )
            explain_sys = (
                "You are ClosetMind's Vietnamese stylist copywriter. Return ONLY JSON matching the schema.\n"
                "Input contains an array of selected outfits (each with occasion, optional weather, and ONLY the chosen items' verified metadata).\n"
                "Output \"items\" with the EXACT SAME count and order as input \"outfits\":\n"
                "- explanation: 1-2 natural, concise Vietnamese sentences describing ONLY the actual selected items, their exact colors/fits/patterns, why they fit the occasion, stylePreset, and weather.\n"
                "- styleBadges: 0-3 very short Vietnamese tags (2-4 words each, <= 40 chars) backed strictly by the items or weather.\n"
                "NEVER leak raw English enum tokens. NEVER fabricate fabrics/materials not present in item metadata."
            )
            explain_user = json.dumps(
                {
                    "stylePreset": "smart_casual",
                    "stylePresetLabelVi": "Thanh lịch hiện đại",
                    "destinationName": None,
                    "outfits": [
                        {
                            "occasion": "work",
                            "occasionLabelVi": "Đi làm",
                            "weather": {"tempMinC": 25.0, "tempMaxC": 31.0, "rainProb": 10, "conditionCode": 1, "conditionVi": "Ít mây"},
                            "items": [
                                {"name": "Áo sơ mi be", "category": "top", "colors": ["beige"], "formality": "smart_casual", "weatherWeight": "light", "details": []},
                                {"name": "Quần kaki be", "category": "pants", "colors": ["beige"], "formality": "smart_casual", "weatherWeight": "light", "details": []},
                                {"name": "Sneaker trắng", "category": "shoes", "colors": ["white"], "formality": "casual", "weatherWeight": "light", "details": []},
                            ],
                        },
                        {
                            "occasion": "work",
                            "occasionLabelVi": "Đi làm",
                            "weather": {"tempMinC": 25.0, "tempMaxC": 31.0, "rainProb": 10, "conditionCode": 1, "conditionVi": "Ít mây"},
                            "items": [
                                {"name": "Áo polo navy", "category": "top", "colors": ["blue"], "formality": "smart_casual", "weatherWeight": "medium", "details": []},
                                {"name": "Quần kaki be", "category": "pants", "colors": ["beige"], "formality": "smart_casual", "weatherWeight": "light", "details": []},
                                {"name": "Sneaker trắng", "category": "shoes", "colors": ["white"], "formality": "casual", "weatherWeight": "light", "details": []},
                            ],
                        },
                        {
                            "occasion": "work",
                            "occasionLabelVi": "Đi làm",
                            "weather": {"tempMinC": 25.0, "tempMaxC": 31.0, "rainProb": 10, "conditionCode": 1, "conditionVi": "Ít mây"},
                            "items": [
                                {"name": "Sơ mi Oxford trắng", "category": "top", "colors": ["white"], "formality": "smart_casual", "weatherWeight": "light", "details": []},
                                {"name": "Quần kaki be", "category": "pants", "colors": ["beige"], "formality": "smart_casual", "weatherWeight": "light", "details": []},
                                {"name": "Giày lười da nâu", "category": "shoes", "colors": ["brown"], "formality": "smart_casual", "weatherWeight": "medium", "details": []},
                            ],
                        },
                    ],
                },
                ensure_ascii=False,
            )
            p_sum = c_sum = t_sum = 0
            req_bytes = 0
            keys = llm_cfg.get("keys") or [llm_cfg["key"]]
            with httpx.Client(timeout=40.0) as client:
                for idx, (sys_txt, u_txt) in enumerate(((intent_sys, intent_user), (explain_sys, explain_user))):
                    body: dict[str, Any] = {
                        "model": llm_cfg["model"],
                        "messages": [
                            {"role": "system", "content": sys_txt},
                            {"role": "user", "content": u_txt},
                        ],
                        "response_format": {"type": "json_object"},
                    }
                    if llm_cfg.get("use_reasoning_effort"):
                        body["reasoning_effort"] = "low"
                    if llm_cfg["provider"] == "gemini":
                        body["max_tokens"] = 2048
                    else:
                        body["max_completion_tokens"] = 2048
                    req_bytes += len(json.dumps(body, ensure_ascii=False).encode("utf-8"))
                    r = client.post(
                        llm_cfg["url"],
                        headers={"Authorization": f"Bearer {keys[(idx + 2) % len(keys)]}"},
                        json=body,
                    )
                    if r.status_code == 200:
                        u = r.json().get("usage") or {}
                        p_sum += int(u.get("prompt_tokens") or 0)
                        c_sum += int(u.get("completion_tokens") or 0)
                        t_sum += int(u.get("total_tokens") or 0)
            return p_sum, c_sum, t_sum, round(req_bytes / 1024.0, 2)

        int_p_tok, int_c_tok, int_t_tok, int_llm_kb = measure_integrated_llm_tokens()
        print(f"[INTEGRATED TOKENS] prompt={int_p_tok} completion={int_c_tok} total={int_t_tok} reqKb={int_llm_kb}")

        def run_integrated_once(size: int) -> dict[str, Any]:
            wardrobe = make_wardrobe(base_items, size)
            payload = {
                "occasion": "work",
                "stylePreset": "smart_casual",
                "preferences": "đi làm thuyết trình lịch sự, tránh hoodie và đồ ngắn, không mặc màu đen",
                "location": {"latitude": 10.77, "longitude": 106.69},
                "items": [to_dotnet_item(x) for x in wardrobe],
                "excludedOutfits": [],
            }
            req_bytes = len(json.dumps(payload, ensure_ascii=False).encode("utf-8"))
            trace_buffer.clear()
            t0 = time.perf_counter()
            with httpx.Client(timeout=90.0) as client:
                r = client.post(f"http://127.0.0.1:{DOTNET_PORT}/api/outfit-suggestions", json=payload)
            t_end = time.perf_counter()
            total_ms = (t_end - t0) * 1000.0
            events = list(trace_buffer)
            s2 = [e for e in events if e["stage"] == "fashion_ai"]
            if s2:
                s1_ms = max(0.0, (s2[0]["startedAt"] - t0) * 1000.0)
                s2_ms = sum(e["elapsedMs"] for e in s2)
                s3_ms = max(0.0, (t_end - s2[-1]["endedAt"]) * 1000.0)
            else:
                s1_ms = s2_ms = s3_ms = 0.0
            outfits: list[list[str]] = []
            if r.status_code == 200:
                outfits = [o.get("itemIds") or [] for o in (r.json().get("outfits") or [])]
            ev = evaluate_outfits(outfits, {x["id"]: x for x in wardrobe})
            return {
                "status": r.status_code,
                "totalMs": total_ms,
                "stage1IntentMs": s1_ms,
                "stage2FashionAiMs": s2_ms,
                "stage3ExplainMs": s3_ms,
                "overheadMs": max(0.0, total_ms - s1_ms - s2_ms - s3_ms),
                "promptTokens": int_p_tok,
                "completionTokens": int_c_tok,
                "totalTokens": int_t_tok,
                "dotnetReqKb": round(req_bytes / 1024.0, 2),
                "fashionAiReqKb": round(sum(e["reqBytes"] for e in s2) / 1024.0, 2),
                "llmReqKb": int_llm_kb,
                **ev,
            }

        # Warm-up 1 call to cache Open-Meteo, SigLIP text, ONNX session
        print("[WARMUP] 20 items...")
        _ = run_integrated_once(20)
        time.sleep(2.0)

        tn2_integrated: list[dict[str, Any]] = []
        tn2_pure_llm: list[dict[str, Any]] = []
        stage_breakdown: list[dict[str, Any]] = []

        pure_key_cursor = 4
        for size in (20, 50, 100, 200):
            runs_n = 3 if size == 20 else 2
            int_runs: list[dict[str, Any]] = []
            for idx in range(runs_n):
                res = run_integrated_once(size)
                int_runs.append(res)
                print(f"[TN2 Integrated size={size} #{idx+1}] status={res['status']} total={res['totalMs']:.0f}ms tok={res['totalTokens']} pass={res['rulePass']}")
                time.sleep(2.5)

            ok_int = [x for x in int_runs if x["status"] == 200]
            tn2_integrated.append(
                {
                    "size": size,
                    "runs": len(int_runs),
                    "p50Ms": round(float(np.percentile([x["totalMs"] for x in ok_int], 50)), 1) if ok_int else 0.0,
                    "p95Ms": round(float(np.percentile([x["totalMs"] for x in ok_int], 95)), 1) if ok_int else 0.0,
                    "avgPromptTokens": round(float(np.mean([x["promptTokens"] for x in ok_int])), 1) if ok_int else 0.0,
                    "avgTotalTokens": round(float(np.mean([x["totalTokens"] for x in ok_int])), 1) if ok_int else 0.0,
                    "avgDotnetReqKb": round(float(np.mean([x["dotnetReqKb"] for x in ok_int])), 2) if ok_int else 0.0,
                    "avgLlmReqKb": round(float(np.mean([x["llmReqKb"] for x in ok_int])), 2) if ok_int else 0.0,
                    "passRatePct": round(100.0 * sum(1 for x in int_runs if x["rulePass"]) / len(int_runs), 1),
                    "hallucinatedTotal": sum(x["hallucinated"] for x in int_runs),
                    "rawRuns": int_runs,
                }
            )
            if size in (20, 100) and ok_int:
                stage_breakdown.append(
                    {
                        "size": size,
                        "runs": len(ok_int),
                        "stage1IntentP50Ms": round(float(np.percentile([x["stage1IntentMs"] for x in ok_int], 50)), 1),
                        "stage2FashionAiP50Ms": round(float(np.percentile([x["stage2FashionAiMs"] for x in ok_int], 50)), 1),
                        "stage3ExplainP50Ms": round(float(np.percentile([x["stage3ExplainMs"] for x in ok_int], 50)), 1),
                        "overheadP50Ms": round(float(np.percentile([x["overheadMs"] for x in ok_int], 50)), 1),
                        "totalP50Ms": round(float(np.percentile([x["totalMs"] for x in ok_int], 50)), 1),
                    }
                )

            w_size = make_wardrobe(base_items, size)
            llm_runs: list[dict[str, Any]] = []
            for idx in range(2):
                lres = call_pure_llm(llm_cfg, w_size, key_idx=pure_key_cursor)
                pure_key_cursor += 1
                llm_runs.append(lres)
                print(f"[TN2 PureLLM size={size} #{idx+1}] status={lres['status']} ms={lres['elapsedMs']:.0f} tok={lres['totalTokens']} pass={lres['rulePass']}")
                time.sleep(2.5)

            ok_llm = [x for x in llm_runs if x["status"] == 200]
            errs = [x["error"] for x in llm_runs if x.get("error")]
            tn2_pure_llm.append(
                {
                    "size": size,
                    "runs": len(llm_runs),
                    "p50Ms": round(float(np.percentile([x["elapsedMs"] for x in ok_llm], 50)), 1) if ok_llm else 0.0,
                    "avgPromptTokens": round(float(np.mean([x["promptTokens"] for x in ok_llm])), 1) if ok_llm else 0.0,
                    "avgTotalTokens": round(float(np.mean([x["totalTokens"] for x in ok_llm])), 1) if ok_llm else 0.0,
                    "avgReqKb": round(float(np.mean([x["reqKb"] for x in llm_runs])), 2),
                    "passRatePct": round(100.0 * sum(1 for x in llm_runs if x["rulePass"]) / len(llm_runs), 1),
                    "hallucinatedTotal": sum(x["hallucinated"] for x in llm_runs),
                    "note": ", ".join(sorted(set(errs))) if errs else None,
                    "rawRuns": llm_runs,
                }
            )

        print("[TN3b] Running concurrency 1->50 on Fashion Core...")
        concurrency = asyncio.run(run_tn3_concurrency(base_items, ai_proc.pid))
        for c in concurrency:
            print(f"[TN3b users={c['users']}] ok={c['okCount']}/{c['users']} p50={c['p50Ms']}ms rps={c['throughputRps']}")
        assert all(c["okCount"] == c["users"] for c in concurrency), f"TN3b concurrency had failures: {concurrency}"

        report = {
            "meta": {
                "generatedAt": dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
                "llmProvider": llm_cfg["provider"],
                "llmModel": llm_cfg["model"],
                "aiScoringBackend": ai_health.get("scoringBackend"),
                "aiEmbedBackend": ai_health.get("embedBackend"),
            },
            "tn2": {"integrated": tn2_integrated, "pureLlm": tn2_pure_llm},
            "tn3": {"stageBreakdown": stage_breakdown, "concurrency": concurrency},
        }
        OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
        OUT_JSON.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
        OUT_HTML.parent.mkdir(parents=True, exist_ok=True)
        OUT_HTML.write_text(render_html(report), encoding="utf-8")
        print(f"[DONE] Wrote {OUT_JSON} and {OUT_HTML}")
    finally:
        for p in (dotnet_proc, ai_proc):
            if p is not None and p.poll() is None:
                p.terminate()
                try:
                    p.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    p.kill()


if __name__ == "__main__":
    main()
