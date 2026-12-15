"""Run the 12-case ClosetMind benchmark against FashionRecommendationEngine."""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from ml.fashion_core.model import OutfitScorerAdapter
from ml.fashion_core.normalizer_and_engine import FashionRecommendationEngine
from ml.fashion_core.schemas import RecommendRequest, WardrobeItemInput


def verify_case(case: dict, res, item_lookup: dict[str, WardrobeItemInput]) -> tuple[bool, list[str]]:
    exp = case.get("expect", {})
    errs: list[str] = []

    if "expectStatus" in exp and res.status != exp["expectStatus"]:
        errs.append(f"Expected status={exp['expectStatus']}, got {res.status}")
    if exp.get("expectConflictNote") and not res.conflictNotes:
        errs.append("Expected conflictNotes to be non-empty")

    active_outfits = []
    if res.mode == "single_top3":
        active_outfits = res.outfits
        if "minOutfits" in exp and len(res.outfits) < exp["minOutfits"]:
            errs.append(f"Expected >= {exp['minOutfits']} outfits, got {len(res.outfits)}")
    elif res.mode == "weekly_no_repeat":
        active_outfits = [d.outfit for d in res.weekly if d.outfit]
        if "weeklyDays" in exp and len(res.weekly) != exp["weeklyDays"]:
            errs.append(f"Expected {exp['weeklyDays']} days, got {len(res.weekly)}")
        if exp.get("noRepeatTops"):
            tops = [
                next((i for i in o.itemIds if item_lookup[i].cat in ("top", "dress")), None)
                for o in active_outfits
            ]
            tops = [t for t in tops if t]
            if len(tops) != len(set(tops)):
                errs.append("Duplicate top found in 7-day plan")
        if exp.get("noAdjacentRepeatBots"):
            bots = [
                next((i for i in o.itemIds if item_lookup[i].cat in ("pants", "skirt")), None)
                for o in active_outfits
            ]
            for idx in range(1, len(bots)):
                if bots[idx] and bots[idx] == bots[idx - 1]:
                    errs.append(f"Adjacent bottom repeat at day {idx}")
    else:
        if res.travel is None:
            errs.append("Expected travel plan")
        else:
            active_outfits = [d.outfit for d in res.travel.days if d.outfit]
            if "travelDays" in exp and len(res.travel.days) != exp["travelDays"]:
                errs.append(f"Expected {exp['travelDays']} travel days, got {len(res.travel.days)}")

    if "expectCIR" in exp:
        has_cir = len(res.missingItemsCIR) > 0
        if has_cir != exp["expectCIR"]:
            errs.append(f"Expected CIR={exp['expectCIR']}, got {has_cir}")

    for o in active_outfits:
        for iid in o.itemIds:
            it = item_lookup[iid]
            if exp.get("noHoodie") and it.isHoodie:
                errs.append(f"Hoodie {iid} leaked")
            if exp.get("noShort") and it.isShort:
                errs.append(f"Short item {iid} leaked")
            if exp.get("noHeavy") and it.weight == "heavy":
                errs.append(f"Heavy item {iid} leaked")
            if exp.get("noOuterwear") and it.cat == "outerwear":
                errs.append(f"Outerwear {iid} leaked")
            for bc in exp.get("bannedColors", []):
                if bc in it.colors:
                    errs.append(f"Banned color {bc} leaked in {iid}")
        if "pinnedId" in exp and exp["pinnedId"] not in o.itemIds:
            errs.append(f"Pinned item {exp['pinnedId']} missing")

    return len(errs) == 0, errs


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--weights", default=None, help="Optional artifacts directory containing .onnx or .pt")
    args = parser.parse_args()

    cases_path = Path(__file__).resolve().parent / "cases_closetmind.json"
    data = json.loads(cases_path.read_text(encoding="utf-8"))
    all_items = [WardrobeItemInput(**it) for it in data["items"]]
    item_lookup = {i.id: i for i in all_items}

    scorer = OutfitScorerAdapter(Path(args.weights)) if args.weights else OutfitScorerAdapter()
    engine = FashionRecommendationEngine(scorer=scorer)

    passed = 0
    rows_out = []
    print(f"=== ClosetMind 12-Case Benchmark (backend={scorer.backend_mode}) ===")
    for case in data["cases"]:
        wardrobe = [i for i in all_items if not (case.get("stripOuterwear") and i.cat == "outerwear")]
        req_dict = dict(case["request"])
        req_dict["wardrobe"] = [i.model_dump() for i in wardrobe]
        req = RecommendRequest(**req_dict)

        t0 = time.perf_counter()
        res = engine.recommend(req)
        ms = (time.perf_counter() - t0) * 1000.0

        ok, errs = verify_case(case, res, item_lookup)
        if ok:
            passed += 1
        mark = "PASS" if ok else "FAIL"
        print(f"[{mark}] {case['id']:<32} | {ms:5.1f} ms | kept={res.debugAudit.keptCount:2d}/{res.debugAudit.rawCount:2d} | {case['title']}")
        if errs:
            print("       Errors:", "; ".join(errs))
        rows_out.append({"id": case["id"], "passed": ok, "ms": round(ms, 2), "errors": errs})

    report_dir = ROOT / "ml" / "artifacts"
    report_dir.mkdir(parents=True, exist_ok=True)
    report_path = report_dir / "benchmark_report.json"
    report_path.write_text(
        json.dumps({"backend": scorer.backend_mode, "passed": passed, "total": len(data["cases"]), "cases": rows_out}, indent=2),
        encoding="utf-8",
    )
    print(f"=== Summary: {passed}/{len(data['cases'])} PASS | Report: {report_path} ===")
    return 0 if passed == len(data["cases"]) else 1


if __name__ == "__main__":
    raise SystemExit(main())
