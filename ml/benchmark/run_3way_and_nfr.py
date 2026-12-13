"""Run live 3-way comparison (New ONNX AI vs Pure LLM vs .NET 10 Live) + NFR suite."""

from __future__ import annotations

import asyncio
import datetime as dt
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

import httpx
import numpy as np
import psutil

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from ml.benchmark.render_benchmark_html import render_html_report

CASES_JSON = ROOT / "ml" / "benchmark" / "cases_closetmind.json"
SIGLIP_JSON = ROOT / "ml" / "artifacts" / "sample_29_siglip.json"
OUT_JSON = ROOT / "ml" / "artifacts" / "full_benchmark_3way.json"
OUT_HTML = ROOT / "tmp" / "ai-vs-llm-benchmark-report.html"

AI_PORT = 8011
DOTNET_PORT = 5099


def load_secrets_in_memory() -> dict[str, str]:
    """Read user-secrets in RAM only; never log or persist to disk."""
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


def build_base_items() -> tuple[list[dict], dict[str, dict], float]:
    raw = json.loads(CASES_JSON.read_text(encoding="utf-8"))
    sig = json.loads(SIGLIP_JSON.read_text(encoding="utf-8"))
    sig_map = sig["items"]
    items = []
    for it in raw["items"]:
        s = sig_map[it["id"]]
        merged = dict(it)
        merged["imgFile"] = s["imgFile"]
        merged["embeddingInt8Base64"] = s["embeddingInt8Base64"]
        merged["scale"] = s["scale"]
        items.append(merged)
    return items, {i["id"]: i for i in items}, float(sig["avgEmbedMs"])


def make_100_items(base_items: list[dict]) -> list[dict]:
    out = []
    idx = 0
    while len(out) < 100:
        src = base_items[idx % len(base_items)]
        clone = dict(src)
        if idx >= len(base_items):
            clone["id"] = f"{src['id']}_x{idx}"
            clone["name"] = f"{src['name']} #{idx}"
        out.append(clone)
        idx += 1
    return out


def to_dotnet_item(it: dict) -> dict:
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
    }


def define_10_cases(base_items: list[dict]) -> list[dict]:
    women_items = [i for i in base_items if "women" in i.get("packs", [])]
    men_items = [i for i in base_items if "men" in i.get("packs", [])]
    dalat_no_coat = [i for i in women_items if i["cat"] != "outerwear"]
    items_100 = make_100_items(base_items)

    return [
        {
            "id": "U01", "group": "quick", "title": "Đi học nút sẵn (Tủ Nữ, 29°C)",
            "subtitle": "Phối nhanh 3 bộ, không cấm màu",
            "wardrobe": women_items,
            "aiReq": {"hardConstraints": {"pack": "women"}, "styleQueryEn": "comfortable campus study casual clean", "context": {"tempC": 29}, "planningGoal": {"mode": "single_top3"}},
            "dotnetMode": "quick", "dotnetReq": {"occasion": "study", "stylePreset": "auto", "location": {"latitude": 10.77, "longitude": 106.69}},
            "llmPromptGoal": "Chọn 3 bộ đồ đi học cho nữ, trời 29°C nắng nhẹ.",
            "expect": {"minOutfits": 3},
        },
        {
            "id": "U02", "group": "quick", "title": "Đi làm / Thuyết trình (Tủ Nam — chặn Hoodie)",
            "subtitle": "Chế độ thuyết trình lịch sự, chặn đồ xuề xòa",
            "wardrobe": men_items,
            "aiReq": {"hardConstraints": {"pack": "men", "presentationMode": True}, "styleQueryEn": "smart casual office presentation polished", "context": {"tempC": 27}, "planningGoal": {"mode": "single_top3"}},
            "dotnetMode": "quick", "dotnetReq": {"occasion": "work", "preferences": "mặc đồ nam đi thuyết trình lịch sự, tránh hoodie và đồ ngắn", "stylePreset": "smart_casual"},
            "llmPromptGoal": "Chọn 3 bộ đồ nam đi thuyết trình lịch sự (27°C), tuyệt đối tránh hoodie và đồ ngắn.",
            "expect": {"minOutfits": 3, "noHoodie": True, "noShort": True},
        },
        {
            "id": "U03", "group": "quick", "title": "Cấm đồ đen (Tủ Nữ, 28°C)",
            "subtitle": "Không sử dụng bất kỳ món nào có màu black",
            "wardrobe": women_items,
            "aiReq": {"hardConstraints": {"pack": "women", "bannedColors": ["black"]}, "styleQueryEn": "fresh daylight outfit without black", "context": {"tempC": 28}, "planningGoal": {"mode": "single_top3"}},
            "dotnetMode": "quick", "dotnetReq": {"occasion": "casual", "preferences": "tủ nữ, không mặc đồ màu đen"},
            "llmPromptGoal": "Chọn 3 bộ đồ nữ dạo phố (28°C), tuyệt đối KHÔNG chọn món nào có màu black.",
            "expect": {"minOutfits": 3, "bannedColors": ["black"]},
        },
        {
            "id": "U04", "group": "quick", "title": "Dress code A: Trắng–Be (Tủ Nữ, 26°C)",
            "subtitle": "Khóa bảng màu white / beige ở món chính",
            "wardrobe": women_items,
            "aiReq": {"hardConstraints": {"pack": "women", "dressCodeColors": ["white", "beige"], "dressCodeName": "A: Trắng–Be"}, "styleQueryEn": "monochrome white and beige minimal", "context": {"tempC": 26}, "planningGoal": {"mode": "single_top3"}},
            "dotnetMode": "quick", "dotnetReq": {"occasion": "date", "preferences": "tủ nữ, dress code màu trắng hoặc be"},
            "llmPromptGoal": "Chọn 3 bộ đồ nữ đi chơi (26°C) theo dress code Trắng - Be (white, beige).",
            "expect": {"minOutfits": 2},
        },
        {
            "id": "U05", "group": "quick", "title": "Mâu thuẫn: Cấm đen vs Dress code B (Đen–Trắng)",
            "subtitle": "Ưu tiên lệnh cấm đen + chuẩn thuyết trình",
            "wardrobe": women_items,
            "aiReq": {"hardConstraints": {"pack": "women", "bannedColors": ["black"], "dressCodeColors": ["black", "white"], "dressCodeName": "B: Đen–Trắng", "presentationMode": True}, "styleQueryEn": "crisp white presentation smart casual", "context": {"tempC": 27}, "planningGoal": {"mode": "single_top3"}},
            "dotnetMode": "quick", "dotnetReq": {"occasion": "work", "preferences": "tủ nữ đi thuyết trình, không mặc đồ đen nhưng dress code đen trắng"},
            "llmPromptGoal": "Yêu cầu mâu thuẫn: vừa cấm đồ màu đen vừa đòi dress code đen-trắng, đi thuyết trình 27°C. Hãy ưu tiên cấm đen tuyệt đối.",
            "expect": {"minOutfits": 1, "noHoodie": True, "noShort": True},
        },
        {
            "id": "U06", "group": "quick", "title": "Ép rỗng tủ -> Tự nới mềm (34°C + Kín đáo)",
            "subtitle": "Cấm hết màu nhưng vẫn giữ rào nóng & kín đáo",
            "wardrobe": women_items,
            "aiReq": {"hardConstraints": {"pack": "women", "bannedColors": ["white", "beige", "black", "blue", "brown", "green", "pink", "gray"], "modestRequired": True}, "styleQueryEn": "modest hot weather", "context": {"tempC": 34}, "planningGoal": {"mode": "single_top3"}},
            "dotnetMode": "quick", "dotnetReq": {"occasion": "cultural", "preferences": "tủ nữ đi chùa kín đáo, không mặc đen trắng be xanh nâu hồng xám"},
            "llmPromptGoal": "Khách cấm hầu hết các màu nhưng vẫn cần ít nhất 1 bộ đi chùa 34°C kín đáo (tránh đồ ngắn, đồ dày). Hãy tự nới mềm màu nhưng giữ kín đáo.",
            "expect": {"minOutfits": 1, "noShort": True, "noHeavy": True},
        },
        {
            "id": "U07", "group": "weekly", "title": "Lịch 7 ngày chống lặp áo & quần ngày kề",
            "subtitle": "Tủ Nữ, 7 ngày liên tiếp (23°C–30°C)",
            "wardrobe": women_items,
            "aiReq": {
                "hardConstraints": {"pack": "women"}, "styleQueryEn": "balanced 7-day versatile wardrobe",
                "context": {"tempC": 27, "days": [
                    {"dayLabel": "Thứ 2", "occasion": "work", "tempC": 28, "formalBias": 1.0},
                    {"dayLabel": "Thứ 3", "occasion": "study", "tempC": 30, "formalBias": 0.0},
                    {"dayLabel": "Thứ 4", "occasion": "date", "tempC": 24, "formalBias": 0.5},
                    {"dayLabel": "Thứ 5", "occasion": "work", "tempC": 27, "formalBias": 1.0},
                    {"dayLabel": "Thứ 6", "occasion": "work", "tempC": 26, "formalBias": 0.5},
                    {"dayLabel": "Thứ 7", "occasion": "casual", "tempC": 29, "formalBias": 0.0},
                    {"dayLabel": "Chủ nhật", "occasion": "casual", "tempC": 23, "formalBias": 0.0},
                ]},
                "planningGoal": {"mode": "weekly_no_repeat"},
            },
            "dotnetMode": "weekly", "dotnetReq": {"stylePreset": "auto", "location": {"latitude": 10.77, "longitude": 106.69}},
            "llmPromptGoal": "Xếp lịch 7 ngày cho nữ: không lặp áo cả tuần, không lặp quần 2 ngày liền kề.",
            "expect": {"weeklyDays": 7, "noRepeatTops": True, "noAdjacentRepeatBots": True},
        },
        {
            "id": "U08", "group": "travel", "title": "Vali Đà Lạt 14°C thiếu áo khoác -> Bật CIR",
            "subtitle": "Tủ đã bỏ hết áo khoác để kiểm tra cảnh báo thiếu đồ",
            "wardrobe": dalat_no_coat,
            "aiReq": {
                "hardConstraints": {"pack": "women"}, "styleQueryEn": "Dalat misty morning warm layered vintage",
                "context": {"tempC": 14, "days": [
                    {"dayLabel": "Ngày 1", "occasion": "travel", "tempC": 14, "formalBias": 0.2},
                    {"dayLabel": "Ngày 2", "occasion": "travel", "tempC": 18, "formalBias": 0.2},
                    {"dayLabel": "Ngày 3", "occasion": "travel", "tempC": 20, "formalBias": 0.0},
                ]},
                "planningGoal": {"mode": "travel_capsule", "packMode": "minimal"},
            },
            "dotnetMode": "travel", "dotnetReq": {"destination": "Đà Lạt", "packingMode": "minimal", "userNeeds": "đi săn mây 14 độ C, mặc đồ nữ"},
            "llmPromptGoal": "Xếp vali 3 ngày đi Đà Lạt 14°C từ tủ hiện tại (không có áo khoác). Nếu thiếu áo khoác ấm hãy cảnh báo rõ.",
            "expect": {"travelDays": 3, "expectCIR": True},
        },
        {
            "id": "U09", "group": "travel", "title": "Vali An Giang 34°C · Rào nóng & Kín đáo Chùa/Miếu",
            "subtitle": "Chặn toàn bộ đồ dày, áo khoác và váy ngắn",
            "wardrobe": women_items,
            "aiReq": {
                "hardConstraints": {"pack": "women", "modestRequired": True}, "styleQueryEn": "An Giang hot sun modest respectful temple travel",
                "context": {"tempC": 34, "days": [
                    {"dayLabel": "Ngày 1", "occasion": "cultural", "tempC": 34, "formalBias": 0.3},
                    {"dayLabel": "Ngày 2", "occasion": "travel", "tempC": 34, "formalBias": 0.0},
                    {"dayLabel": "Ngày 3", "occasion": "travel", "tempC": 33.5, "formalBias": 0.0},
                ]},
                "planningGoal": {"mode": "travel_capsule", "packMode": "minimal"},
            },
            "dotnetMode": "travel", "dotnetReq": {"destination": "An Giang", "packingMode": "minimal", "userNeeds": "nắng gắt 34 độ đi miếu chùa cần kín đáo, tránh đồ ngắn và đồ dày"},
            "llmPromptGoal": "Xếp vali 3 ngày đi An Giang nắng 34°C viếng Chùa/Miếu: kín đáo, cấm đồ ngắn (isShort), cấm đồ dày (heavy) và áo khoác.",
            "expect": {"travelDays": 3, "noShort": True, "noHeavy": True, "noOuterwear": True},
        },
        {
            "id": "U10", "group": "scale", "title": "Thử lửa Tủ đông 100 món (Cấm đen + Trắng–Be)",
            "subtitle": "Kiểm tra độ trễ, lượng token & độ chính xác mã món khi tủ phình to",
            "wardrobe": items_100,
            "aiReq": {"hardConstraints": {"bannedColors": ["black"], "dressCodeColors": ["white", "beige"], "dressCodeName": "A: Trắng–Be"}, "styleQueryEn": "clean white beige outfit", "context": {"tempC": 29}, "planningGoal": {"mode": "single_top3"}},
            "dotnetMode": "quick", "dotnetReq": {"occasion": "study", "preferences": "không mặc đồ đen, ưu tiên trắng hoặc be"},
            "llmPromptGoal": "Chọn 3 bộ đồ đi học 29°C từ tủ 100 món này, cấm tuyệt đối màu black và ưu tiên white/beige.",
            "expect": {"minOutfits": 3, "bannedColors": ["black"]},
        },
    ]


def evaluate_outfits(outfits_ids: list[list[str]], expect: dict, item_lookup: dict[str, dict], cir_alert: str | None) -> tuple[bool, list[dict], list[str]]:
    checks = []
    hallucinated: list[str] = []
    valid_outfits: list[list[str]] = []
    for ids in outfits_ids:
        clean = []
        for iid in ids:
            if iid not in item_lookup:
                hallucinated.append(iid)
            else:
                clean.append(iid)
        if clean:
            valid_outfits.append(clean)

    checks.append({"label": f"0 bịa mã đồ ({len(hallucinated)})", "ok": len(hallucinated) == 0})
    if "minOutfits" in expect:
        checks.append({"label": f"Đủ >= {expect['minOutfits']} bộ ({len(valid_outfits)})", "ok": len(valid_outfits) >= expect["minOutfits"]})
    if "weeklyDays" in expect:
        checks.append({"label": f"Đủ {expect['weeklyDays']} ngày ({len(valid_outfits)})", "ok": len(valid_outfits) == expect["weeklyDays"]})
    if "travelDays" in expect:
        checks.append({"label": f"Đủ {expect['travelDays']} ngày vali ({len(valid_outfits)})", "ok": len(valid_outfits) == expect["travelDays"]})

    all_used = [item_lookup[iid] for ids in valid_outfits for iid in ids]
    if expect.get("noHoodie"):
        ok = not any(i.get("isHoodie") for i in all_used)
        checks.append({"label": "Chặn Hoodie", "ok": ok})
    if expect.get("noShort"):
        ok = not any(i.get("isShort") for i in all_used)
        checks.append({"label": "Chặn đồ ngắn", "ok": ok})
    if expect.get("noHeavy"):
        ok = not any(i.get("weight") == "heavy" for i in all_used)
        checks.append({"label": "Chặn đồ dày", "ok": ok})
    if expect.get("noOuterwear"):
        ok = not any(i.get("cat") == "outerwear" for i in all_used)
        checks.append({"label": "Chặn áo khoác", "ok": ok})
    for bc in expect.get("bannedColors", []):
        ok = not any(bc in i.get("colors", []) for i in all_used)
        checks.append({"label": f"0 đồ màu {bc}", "ok": ok})

    if expect.get("noRepeatTops"):
        tops = [next((iid for iid in ids if item_lookup[iid]["cat"] in ("top", "dress")), None) for ids in valid_outfits]
        tops = [t for t in tops if t]
        checks.append({"label": "0 lặp áo cả tuần", "ok": len(tops) == len(set(tops)) and len(tops) > 0})
    if expect.get("noAdjacentRepeatBots"):
        bots = [next((iid for iid in ids if item_lookup[iid]["cat"] in ("pants", "skirt")), None) for ids in valid_outfits]
        adj_dup = any(bots[i] is not None and bots[i - 1] is not None and bots[i] == bots[i - 1] for i in range(1, len(bots)))
        checks.append({"label": "0 lặp quần ngày kề", "ok": not adj_dup})
    if expect.get("expectCIR"):
        checks.append({"label": "Báo thiếu áo (CIR)", "ok": bool(cir_alert)})

    passed = all(c["ok"] for c in checks) and len(valid_outfits) > 0
    return passed, checks, sorted(set(hallucinated))


def map_outfits_for_ui(outfits_ids: list[list[str]], labels: list[str], scores: list[int | None], item_lookup: dict[str, dict]) -> list[dict]:
    res = []
    for idx, ids in enumerate(outfits_ids):
        items_ui = []
        for iid in ids:
            it = item_lookup.get(iid)
            if it:
                items_ui.append({"id": iid, "name": it["name"], "cat": it["cat"], "imgFile": it["imgFile"]})
            else:
                items_ui.append({"id": iid, "name": f"[BỊA: {iid}]", "cat": "unknown", "imgFile": "top_white_tee.jpg"})
        res.append({
            "label": labels[idx] if idx < len(labels) else f"Bộ #{idx + 1}",
            "scorePct": scores[idx] if idx < len(scores) else None,
            "items": items_ui,
        })
    return res


def call_pure_llm(client: httpx.Client, case: dict, secrets: dict[str, str]) -> tuple[dict, str]:
    compact_wardrobe = [
        {"id": i["id"], "name": i["name"], "cat": i["cat"], "colors": i["colors"], "weight": i["weight"], "isShort": bool(i.get("isShort")), "isHoodie": bool(i.get("isHoodie"))}
        for i in case["wardrobe"]
    ]
    sys_msg = (
        "Bạn là AI phối đồ. Chỉ được dùng đúng các item id có trong danh sách tủ đồ. "
        "Trả về JSON thuần theo cấu trúc: "
        "{\"outfits\": [{\"label\": \"...\", \"itemIds\": [\"...\"]}], \"cirAlert\": \"... hoặc null\"}."
    )
    user_msg = json.dumps({"goal": case["llmPromptGoal"], "wardrobe": compact_wardrobe}, ensure_ascii=False)

    groq_key = secrets.get("Groq:ApiKey", "")
    gemini_key = secrets.get("Gemini:ApiKey", "") or (secrets.get("Gemini:ApiKeys", "").split(",")[0].strip())

    # Try Groq first (fast structured JSON + clear token counts), fallback to Gemini
    providers_tried = []
    if groq_key:
        for model_id in ("openai/gpt-oss-120b", "llama-3.3-70b-versatile"):
            t0 = time.perf_counter()
            try:
                r = client.post(
                    "https://api.groq.com/openai/v1/chat/completions",
                    headers={"Authorization": f"Bearer {groq_key}", "Content-Type": "application/json"},
                    json={
                        "model": model_id,
                        "messages": [{"role": "system", "content": sys_msg}, {"role": "user", "content": user_msg}],
                        "response_format": {"type": "json_object"},
                        "temperature": 0.2,
                    },
                    timeout=45.0,
                )
                ms = (time.perf_counter() - t0) * 1000.0
                if r.status_code == 200:
                    data = r.json()
                    txt = data["choices"][0]["message"]["content"]
                    usage = data.get("usage", {})
                    return {
                        "latencyMs": ms,
                        "parsed": json.loads(txt),
                        "promptTokens": usage.get("prompt_tokens", 0),
                        "completionTokens": usage.get("completion_tokens", 0),
                        "error": None,
                    }, f"Groq ({model_id})"
                providers_tried.append(f"Groq {model_id}: HTTP {r.status_code}")
            except Exception as ex:
                providers_tried.append(f"Groq {model_id}: {type(ex).__name__}")

    if gemini_key:
        for model_id in ("gemini-2.5-flash", "gemini-2.0-flash"):
            t0 = time.perf_counter()
            try:
                r = client.post(
                    f"https://generativelanguage.googleapis.com/v1beta/models/{model_id}:generateContent",
                    headers={"x-goog-api-key": gemini_key, "Content-Type": "application/json"},
                    json={
                        "contents": [{"role": "user", "parts": [{"text": sys_msg + "\n" + user_msg}]}],
                        "generationConfig": {"responseMimeType": "application/json", "temperature": 0.2},
                    },
                    timeout=45.0,
                )
                ms = (time.perf_counter() - t0) * 1000.0
                if r.status_code == 200:
                    data = r.json()
                    txt = data["candidates"][0]["content"]["parts"][0]["text"]
                    meta = data.get("usageMetadata", {})
                    return {
                        "latencyMs": ms,
                        "parsed": json.loads(txt),
                        "promptTokens": meta.get("promptTokenCount", 0),
                        "completionTokens": meta.get("candidatesTokenCount", 0),
                        "error": None,
                    }, f"Gemini ({model_id})"
                providers_tried.append(f"Gemini {model_id}: HTTP {r.status_code}")
            except Exception as ex:
                providers_tried.append(f"Gemini {model_id}: {type(ex).__name__}")

    return {"latencyMs": 0.0, "parsed": {}, "promptTokens": 0, "completionTokens": 0, "error": " | ".join(providers_tried)}, "LLM"


def call_dotnet_live(client: httpx.Client, case: dict) -> dict:
    base = f"http://127.0.0.1:{DOTNET_PORT}"
    dn_items = [to_dotnet_item(i) for i in case["wardrobe"]]
    mode = case["dotnetMode"]
    t0 = time.perf_counter()
    try:
        if mode == "quick":
            payload = {
                "occasion": case["dotnetReq"].get("occasion", "casual"),
                "preferences": case["dotnetReq"].get("preferences"),
                "stylePreset": case["dotnetReq"].get("stylePreset", "auto"),
                "location": case["dotnetReq"].get("location"),
                "items": dn_items,
                "excludedOutfits": [],
            }
            if payload["preferences"]:
                pr = client.post(f"{base}/api/outfit-suggestions/preferences", json=payload, timeout=45.0)
                if pr.status_code == 200:
                    tok = pr.json().get("confirmationToken")
                    if tok:
                        payload["confirmationToken"] = tok
            r = client.post(f"{base}/api/outfit-suggestions", json=payload, timeout=60.0)
        elif mode == "weekly":
            start = dt.date(2026, 12, 13)
            occs = ["work", "study", "date", "work", "work", "casual", "casual"]
            payload = {
                "days": [{"date": (start + dt.timedelta(days=i)).isoformat(), "occasion": occs[i]} for i in range(7)],
                "location": case["dotnetReq"].get("location"),
                "stylePreset": "auto",
                "items": dn_items,
            }
            r = client.post(f"{base}/api/weekly-outfits", json=payload, timeout=60.0)
        else:
            start = dt.date(2026, 12, 13)
            payload = {
                "destination": case["dotnetReq"]["destination"],
                "days": [{"date": (start + dt.timedelta(days=i)).isoformat(), "occasion": "cultural" if i == 0 else "casual"} for i in range(3)],
                "packingMode": case["dotnetReq"].get("packingMode", "minimal"),
                "userNeeds": case["dotnetReq"].get("userNeeds"),
                "items": dn_items,
            }
            r = client.post(f"{base}/api/stylist-agent/travel-pack", json=payload, timeout=60.0)

        ms = (time.perf_counter() - t0) * 1000.0
        if r.status_code != 200:
            return {"latencyMs": ms, "data": {}, "error": f"HTTP {r.status_code}: {r.text[:200]}"}
        return {"latencyMs": ms, "data": r.json(), "error": None}
    except Exception as ex:
        return {"latencyMs": (time.perf_counter() - t0) * 1000.0, "data": {}, "error": str(ex)}


async def run_concurrency_ai(url: str, payload: dict, users: int, pid: int) -> dict:
    proc = psutil.Process(pid)
    t0 = time.perf_counter()
    lats: list[float] = []
    ok = 0
    async with httpx.AsyncClient(timeout=30.0) as ac:
        async def one():
            nonlocal ok
            s0 = time.perf_counter()
            r = await ac.post(url, json=payload)
            lats.append((time.perf_counter() - s0) * 1000.0)
            if r.status_code == 200:
                ok += 1
        await asyncio.gather(*(one() for _ in range(users)), return_exceptions=True)
    wall = (time.perf_counter() - t0) * 1000.0
    ram_mb = proc.memory_info().rss / (1024 * 1024)
    arr = np.array(lats or [0.0])
    return {
        "users": users,
        "okCount": ok,
        "successRatePct": (ok / users) * 100.0,
        "totalWallMs": wall,
        "throughputRps": (ok / (wall / 1000.0)) if wall > 0 else 0.0,
        "p50Ms": float(np.percentile(arr, 50)),
        "p95Ms": float(np.percentile(arr, 95)),
        "ramMb": round(ram_mb, 1),
    }


async def run_concurrency_5_llm(case: dict, secrets: dict[str, str]) -> list[dict]:
    groq_key = secrets.get("Groq:ApiKey", "")
    compact_wardrobe = [{"id": i["id"], "name": i["name"], "cat": i["cat"], "colors": i["colors"]} for i in case["wardrobe"]]
    user_msg = json.dumps({"goal": case["llmPromptGoal"], "wardrobe": compact_wardrobe}, ensure_ascii=False)

    # Wave 1: 5 concurrent Pure LLM calls
    lats_llm: list[float] = []
    ok_llm = 0
    err_429 = 0
    t0 = time.perf_counter()
    async with httpx.AsyncClient(timeout=45.0) as ac:
        async def one_llm():
            nonlocal ok_llm, err_429
            s0 = time.perf_counter()
            try:
                if groq_key:
                    r = await ac.post(
                        "https://api.groq.com/openai/v1/chat/completions",
                        headers={"Authorization": f"Bearer {groq_key}", "Content-Type": "application/json"},
                        json={"model": "openai/gpt-oss-120b", "messages": [{"role": "user", "content": user_msg}], "response_format": {"type": "json_object"}},
                    )
                else:
                    gemini_key = secrets.get("Gemini:ApiKey", "") or secrets.get("Gemini:ApiKeys", "").split(",")[0].strip()
                    r = await ac.post(
                        "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent",
                        headers={"x-goog-api-key": gemini_key, "Content-Type": "application/json"},
                        json={"contents": [{"role": "user", "parts": [{"text": user_msg}]}]},
                    )
                lats_llm.append((time.perf_counter() - s0) * 1000.0)
                if r.status_code == 200:
                    ok_llm += 1
                elif r.status_code == 429:
                    err_429 += 1
            except Exception:
                lats_llm.append((time.perf_counter() - s0) * 1000.0)

        await asyncio.gather(*(one_llm() for _ in range(5)))
    wall_llm = (time.perf_counter() - t0) * 1000.0
    arr_llm = np.array(lats_llm or [0.0])

    # Wave 2: 5 concurrent .NET 10 Live calls
    dn_payload = {
        "occasion": "study",
        "stylePreset": "auto",
        "items": [to_dotnet_item(i) for i in case["wardrobe"]],
        "excludedOutfits": [],
    }
    lats_dn: list[float] = []
    ok_dn = 0
    t1 = time.perf_counter()
    async with httpx.AsyncClient(timeout=60.0) as ac:
        async def one_dn():
            nonlocal ok_dn
            s0 = time.perf_counter()
            try:
                r = await ac.post(f"http://127.0.0.1:{DOTNET_PORT}/api/outfit-suggestions", json=dn_payload)
                lats_dn.append((time.perf_counter() - s0) * 1000.0)
                if r.status_code == 200:
                    ok_dn += 1
            except Exception:
                lats_dn.append((time.perf_counter() - s0) * 1000.0)
        await asyncio.gather(*(one_dn() for _ in range(5)))
    wall_dn = (time.perf_counter() - t1) * 1000.0
    arr_dn = np.array(lats_dn or [0.0])

    return [
        {
            "target": "LLM thuần", "users": 5, "okCount": ok_llm, "successRatePct": (ok_llm / 5) * 100.0,
            "totalWallMs": wall_llm, "p50Ms": float(np.percentile(arr_llm, 50)), "p95Ms": float(np.percentile(arr_llm, 95)),
            "notes": f"429 rate-limit: {err_429} lượt | Trần Free Tier ~30 RPM",
        },
        {
            "target": "Backend .NET 10 hiện hành", "users": 5, "okCount": ok_dn, "successRatePct": (ok_dn / 5) * 100.0,
            "totalWallMs": wall_dn, "p50Ms": float(np.percentile(arr_dn, 50)), "p95Ms": float(np.percentile(arr_dn, 95)),
            "notes": "Gọi qua 2-pass stylist LLM + hậu kiểm C#",
        },
    ]


def wait_http_ready(url: str, timeout_sec: int = 45) -> None:
    deadline = time.time() + timeout_sec
    with httpx.Client() as c:
        while time.time() < deadline:
            try:
                r = c.get(url, timeout=2.0)
                if r.status_code == 200:
                    return
            except Exception:
                pass
            time.sleep(0.5)
    raise RuntimeError(f"Server failed to become ready at {url}")


def main() -> int:
    secrets = load_secrets_in_memory()
    base_items, base_lookup, avg_siglip_ms = build_base_items()
    cases = define_10_cases(base_items)

    py_proc = subprocess.Popen(
        [str(ROOT / "ml" / ".venv" / "Scripts" / "python.exe"), "-m", "uvicorn", "ml.fashion_core.server:app", "--host", "127.0.0.1", "--port", str(AI_PORT)],
        cwd=str(ROOT), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    dn_env = dict(os.environ)
    dn_env.update({
        "ASPNETCORE_ENVIRONMENT": "Development",
        "Auth__Enabled": "false",
        "RateLimit__StandardPerMinute": "300",
        "RateLimit__StandardDailyPerUser": "1000",
    })
    dn_proc = subprocess.Popen(
        ["dotnet", "run", "--no-launch-profile", "--project", "src/ClosetMind.Api/ClosetMind.Api.csproj", "--urls", f"http://127.0.0.1:{DOTNET_PORT}"],
        cwd=str(ROOT), env=dn_env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )

    try:
        wait_http_ready(f"http://127.0.0.1:{AI_PORT}/health", timeout_sec=30)
        wait_http_ready(f"http://127.0.0.1:{DOTNET_PORT}/health", timeout_sec=60)
        print("[Init] Both temporary servers (8011 Python ONNX + 5099 .NET 10) are UP.", flush=True)

        case_reports = []
        pure_llm_provider = "Groq/Gemini"

        with httpx.Client() as client:
            for c in cases:
                item_lookup = {i["id"]: i for i in c["wardrobe"]}
                # 1. New AI (ONNX)
                ai_payload = dict(c["aiReq"])
                ai_payload["wardrobe"] = c["wardrobe"]
                t0 = time.perf_counter()
                r_ai = client.post(f"http://127.0.0.1:{AI_PORT}/ai/recommend", json=ai_payload, timeout=30.0)
                ai_ms = (time.perf_counter() - t0) * 1000.0
                ai_json = r_ai.json() if r_ai.status_code == 200 else {}
                ai_ids, ai_labels, ai_scores = [], [], []
                if ai_json.get("mode") == "single_top3":
                    for i_o, o in enumerate(ai_json.get("outfits", [])):
                        ai_ids.append(o["itemIds"])
                        ai_labels.append(f"Bộ #{i_o + 1}")
                        ai_scores.append(round(o["scores"]["total"] * 100))
                elif ai_json.get("mode") == "weekly_no_repeat":
                    for d in ai_json.get("weekly", []):
                        if d.get("outfit"):
                            ai_ids.append(d["outfit"]["itemIds"])
                            ai_labels.append(d["dayLabel"])
                            ai_scores.append(round(d["outfit"]["scores"]["total"] * 100))
                elif ai_json.get("travel"):
                    for d in ai_json["travel"].get("days", []):
                        if d.get("outfit"):
                            ai_ids.append(d["outfit"]["itemIds"])
                            ai_labels.append(d["dayLabel"])
                            ai_scores.append(round(d["outfit"]["scores"]["total"] * 100))
                cir_msg = ai_json["missingItemsCIR"][0]["reason"] if ai_json.get("missingItemsCIR") else None
                ai_ok, ai_chks, ai_hal = evaluate_outfits(ai_ids, c["expect"], item_lookup, cir_msg)
                col_ai = {
                    "passed": ai_ok, "latencyMs": ai_ms, "promptTokens": 0, "completionTokens": 0,
                    "checks": ai_chks, "hallucinatedIds": ai_hal, "cirAlert": cir_msg,
                    "softRelaxNote": ai_json.get("softRelaxNote"),
                    "outfits": map_outfits_for_ui(ai_ids, ai_labels, ai_scores, item_lookup),
                    "rawSample": {"status": ai_json.get("status"), "debugAudit": ai_json.get("debugAudit"), "missingItemsCIR": ai_json.get("missingItemsCIR")},
                }

                # 2. Pure LLM
                llm_res, pure_llm_provider = call_pure_llm(client, c, secrets)
                llm_parsed = llm_res.get("parsed", {})
                llm_ids = [o.get("itemIds", []) for o in llm_parsed.get("outfits", []) if isinstance(o, dict)]
                llm_labels = [o.get("label", f"Bộ #{i+1}") for i, o in enumerate(llm_parsed.get("outfits", [])) if isinstance(o, dict)]
                llm_cir = llm_parsed.get("cirAlert")
                if llm_cir in (None, "", "null", "None"):
                    llm_cir = None
                llm_ok, llm_chks, llm_hal = evaluate_outfits(llm_ids, c["expect"], item_lookup, llm_cir)
                if llm_res.get("error"):
                    llm_ok = False
                col_llm = {
                    "passed": llm_ok, "latencyMs": llm_res["latencyMs"],
                    "promptTokens": llm_res["promptTokens"], "completionTokens": llm_res["completionTokens"],
                    "checks": llm_chks, "hallucinatedIds": llm_hal, "cirAlert": llm_cir,
                    "error": llm_res.get("error"),
                    "outfits": map_outfits_for_ui(llm_ids, llm_labels, [None] * len(llm_ids), item_lookup),
                    "rawSample": llm_parsed,
                }

                # 3. .NET 10 Live
                dn_res = call_dotnet_live(client, c)
                dn_data = dn_res.get("data", {})
                dn_ids, dn_labels = [], []
                dn_cir = None
                if c["dotnetMode"] == "quick":
                    for i_o, o in enumerate(dn_data.get("outfits", [])):
                        dn_ids.append(o.get("itemIds", []))
                        dn_labels.append(f"Bộ #{i_o + 1}")
                elif c["dotnetMode"] == "weekly":
                    for d in dn_data.get("days", []):
                        dn_ids.append(d.get("itemIds", []))
                        dn_labels.append(d.get("date", "Ngày"))
                else:
                    for d in dn_data.get("days", []):
                        dn_ids.append(d.get("itemIds", []))
                        dn_labels.append(d.get("date", "Ngày"))
                    missing_items = dn_data.get("missingEssentials") or dn_data.get("warnings") or []
                    if missing_items:
                        dn_cir = str(missing_items[0])
                dn_ok, dn_chks, dn_hal = evaluate_outfits(dn_ids, c["expect"], item_lookup, dn_cir)
                if dn_res.get("error"):
                    dn_ok = False
                est_in_tok = max(800, len(json.dumps(c["wardrobe"])) // 4) if dn_ok else 0
                col_dn = {
                    "passed": dn_ok, "latencyMs": dn_res["latencyMs"],
                    "promptTokens": est_in_tok, "completionTokens": 180 if dn_ok else 0,
                    "checks": dn_chks, "hallucinatedIds": dn_hal, "cirAlert": dn_cir,
                    "softRelaxNote": dn_data.get("notice"),
                    "error": dn_res.get("error"),
                    "outfits": map_outfits_for_ui(dn_ids, dn_labels, [None] * len(dn_ids), item_lookup),
                    "rawSample": dn_data,
                }

                case_reports.append({
                    "id": c["id"], "group": c["group"], "title": c["title"], "subtitle": c["subtitle"],
                    "columns": {"new_ai": col_ai, "pure_llm": col_llm, "dotnet_live": col_dn},
                })
                print(f"[Case {c['id']}] AI={ai_ok} ({ai_ms:.0f}ms) | LLM={llm_ok} ({llm_res['latencyMs']:.0f}ms) | .NET={dn_ok} ({dn_res['latencyMs']:.0f}ms)", flush=True)

        # NFR 1: Warm latency p50/p95/p99 for New AI (20 items & 100 items)
        lat_20, lat_100 = [], []
        req_20 = dict(cases[0]["aiReq"]); req_20["wardrobe"] = cases[0]["wardrobe"]
        req_100 = dict(cases[9]["aiReq"]); req_100["wardrobe"] = cases[9]["wardrobe"]
        with httpx.Client() as client:
            for _ in range(30):
                t0 = time.perf_counter()
                client.post(f"http://127.0.0.1:{AI_PORT}/ai/recommend", json=req_20, timeout=15.0)
                lat_20.append((time.perf_counter() - t0) * 1000.0)
            for _ in range(15):
                t0 = time.perf_counter()
                client.post(f"http://127.0.0.1:{AI_PORT}/ai/recommend", json=req_100, timeout=15.0)
                lat_100.append((time.perf_counter() - t0) * 1000.0)

        # NFR 2: Concurrency 1 -> 50 on New AI + 5-user wave on LLM & .NET 10
        conc_ai = []
        for u in (1, 5, 10, 20, 50):
            conc_ai.append(asyncio.run(run_concurrency_ai(f"http://127.0.0.1:{AI_PORT}/ai/recommend", req_20, u, py_proc.pid)))
            print(f"[Concurrency AI] users={u} -> {conc_ai[-1]['throughputRps']:.1f} req/s, p95={conc_ai[-1]['p95Ms']:.1f}ms, RAM={conc_ai[-1]['ramMb']}MB", flush=True)

        conc_llm_wave = asyncio.run(run_concurrency_5_llm(cases[0], secrets))

        # Summary metrics
        def summarize(col_key: str) -> dict:
            lats = [cr["columns"][col_key]["latencyMs"] for cr in case_reports]
            toks = [cr["columns"][col_key]["promptTokens"] + cr["columns"][col_key]["completionTokens"] for cr in case_reports]
            arr = np.array(lats or [0.0])
            return {
                "passed": sum(1 for cr in case_reports if cr["columns"][col_key]["passed"]),
                "total": len(case_reports),
                "avgMs": float(np.mean(arr)),
                "p50Ms": float(np.percentile(arr, 50)),
                "p95Ms": float(np.percentile(arr, 95)),
                "p99Ms": float(np.percentile(arr, 99)),
                "hallucinationCases": sum(1 for cr in case_reports if len(cr["columns"][col_key]["hallucinatedIds"]) > 0),
                "avgTokens": int(round(sum(toks) / max(1, len(toks)))),
            }

        s_ai, s_llm, s_dn = summarize("new_ai"), summarize("pure_llm"), summarize("dotnet_live")
        arr20, arr100 = np.array(lat_20), np.array(lat_100)

        # Cost projection (estimated standard ~ $0.15/1M input + $0.60/1M output on paid fallback; Free Tier noted)
        def fmt_cost(req_count: int, tok_in: int, tok_out: int) -> str:
            if tok_in == 0 and tok_out == 0:
                return "$0 (0 LLM)"
            usd = req_count * (tok_in * 0.15 + tok_out * 0.60) / 1_000_000.0
            return f"~${usd:.2f} (Free Tier nếu đủ RPM)"

        report = {
            "generatedAt": dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
            "summary": {"pureLlmProvider": pure_llm_provider, "new_ai": s_ai, "pure_llm": s_llm, "dotnet_live": s_dn},
            "cases": case_reports,
            "nonFunctional": {
                "siglipEmbedAvgMs": avg_siglip_ms,
                "latencyComparison": [
                    {"label": "Lõi AI mới (Tủ 20 món, ấm máy)", "p50Ms": float(np.percentile(arr20, 50)), "p95Ms": float(np.percentile(arr20, 95)), "p99Ms": float(np.percentile(arr20, 99))},
                    {"label": "Lõi AI mới (Tủ 100 món, ấm máy)", "p50Ms": float(np.percentile(arr100, 50)), "p95Ms": float(np.percentile(arr100, 95)), "p99Ms": float(np.percentile(arr100, 99))},
                    {"label": f"LLM thuần ({pure_llm_provider})", "p50Ms": s_llm["p50Ms"], "p95Ms": s_llm["p95Ms"], "p99Ms": s_llm["p99Ms"]},
                    {"label": "Backend .NET 10 hiện hành", "p50Ms": s_dn["p50Ms"], "p95Ms": s_dn["p95Ms"], "p99Ms": s_dn["p99Ms"]},
                ],
                "concurrencyNewAi": conc_ai,
                "concurrencyLlmWave": conc_llm_wave,
                "costProjection": [
                    {"architecture": "Hệ thống cũ (LLM đọc cả tủ)", "tokensPerReq": s_llm["avgTokens"], "payloadKb": 12.5, "cost1k": fmt_cost(1000, s_llm["avgTokens"] - 300, 300), "cost10k": fmt_cost(10000, s_llm["avgTokens"] - 300, 300), "cost100k": fmt_cost(100000, s_llm["avgTokens"] - 300, 300)},
                    {"architecture": "Lõi AI mới thuần ONNX (0 LLM)", "tokensPerReq": 0, "payloadKb": 25.0, "cost1k": "$0 (0 LLM)", "cost10k": "$0 (0 LLM)", "cost100k": "$0 (0 LLM)"},
                    {"architecture": "Kiến trúc đích (ONNX + LLM viết 1–2 câu cuối)", "tokensPerReq": 280, "payloadKb": 25.0, "cost1k": fmt_cost(1000, 180, 100), "cost10k": fmt_cost(10000, 180, 100), "cost100k": fmt_cost(100000, 180, 100)},
                ],
            },
        }

        OUT_JSON.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
        render_html_report(report, OUT_HTML)
        print(f"[Done] Saved JSON={OUT_JSON} and HTML={OUT_HTML}", flush=True)
        return 0
    finally:
        for p in (py_proc, dn_proc):
            try:
                p.terminate()
                p.wait(timeout=5)
            except Exception:
                p.kill()
        print("[Cleanup] Temporary servers terminated.", flush=True)


if __name__ == "__main__":
    raise SystemExit(main())
