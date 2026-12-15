"""Generalized rule filtering, conflict resolution, 200-item pruning, and 4-component scoring."""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .model import CATEGORY_TO_ID, OutfitScorerAdapter
from .schemas import (
    DayPlanInput,
    DroppedItemAudit,
    OutfitCandidateResult,
    OutfitRuleInput,
    ScoreBreakdown,
    SoftPreferenceInput,
    WardrobeItemInput,
    WeatherInput,
)

NEUTRAL_COLORS: frozenset[str] = frozenset({"white", "beige", "black", "gray", "brown"})
PRIMARY_DRESS_CODE_CATS: frozenset[str] = frozenset({"top", "pants", "skirt", "dress"})
_CATEGORY_CAPS: dict[str, int] = {"top": 7, "bottom": 6, "dress": 4, "shoes": 3, "outerwear": 3}


@dataclass
class DayFilterResult:
    kept_items: list[WardrobeItemInput]
    dropped_audit: list[DroppedItemAudit]
    effective_rules: list[OutfitRuleInput]
    effective_dress_code_colors: list[str]
    conflict_notes: list[str]
    soft_relaxed: bool
    soft_relax_note: str | None
    relaxed_color_only: bool


def can_make_any_outfit(items: list[WardrobeItemInput]) -> bool:
    """Allow top+bottom or dress even when the wardrobe has no shoes yet."""
    has_top = any(i.cat == "top" for i in items)
    has_bot = any(i.cat in ("pants", "skirt") for i in items)
    has_dress = any(i.cat == "dress" for i in items)
    return (has_top and has_bot) or has_dress


def outfit_key(item_ids: list[str]) -> str:
    return "|".join(sorted(item_ids))


def main_top_id(items: list[WardrobeItemInput]) -> str | None:
    return next((it.id for it in items if it.cat in ("top", "dress")), None)


def main_bot_id(items: list[WardrobeItemInput]) -> str | None:
    return next((it.id for it in items if it.cat in ("pants", "skirt")), None)


def item_matches_field(item: WardrobeItemInput, field: str, value: str) -> bool:
    if field == "category":
        return item.cat == value
    if field == "colors":
        return value in {c.lower() for c in item.colors}
    if field == "pattern":
        if value == "patterned":
            return item.pattern is not None and item.pattern != "solid"
        return item.pattern == value
    if field == "fit":
        return item.fit == value
    if field == "formality":
        return item.formality == value
    if field == "weatherWeight":
        return item.weatherWeight == value
    if field == "lifeTags":
        return value in item.lifeTags
    return False


def resolve_day_conflicts(
    day: DayPlanInput,
) -> tuple[list[OutfitRuleInput], list[str], list[str]]:
    """Resolve bannedColors vs dressCodeColors and require vs exclude rule collisions."""
    conflict_notes: list[str] = []
    banned_main_colors = {
        r.value
        for r in day.hardRules
        if r.mode == "exclude" and r.field == "colors" and r.category in ("all", "top", "pants", "skirt", "dress")
    }
    dc_colors = [c.lower() for c in day.dressCodeColors]
    overlap = [c for c in dc_colors if c in banned_main_colors]
    if overlap:
        dc_colors = [c for c in dc_colors if c not in banned_main_colors]
        conflict_notes.append(
            f"Phát hiện mâu thuẫn: Lệnh cấm màu ({', '.join(overlap)}) trùng với Dress code "
            f"{day.dressCodeName or ''}. Hệ thống ưu tiên lệnh cấm màu và giữ các màu còn lại."
        )

    exclude_keys = {(r.category, r.field, r.value) for r in day.hardRules if r.mode == "exclude"}
    effective_rules: list[OutfitRuleInput] = []
    for r in day.hardRules:
        if r.mode == "require" and (r.category, r.field, r.value) in exclude_keys:
            conflict_notes.append(
                f"Phát hiện mâu thuẫn luật '{r.field}={r.value}' ở nhóm '{r.category}': ưu tiên lệnh cấm."
            )
            continue
        effective_rules.append(r)

    return effective_rules, dc_colors, conflict_notes


def _has_explicit_outerwear_require(rules: list[OutfitRuleInput], pinned_ids: set[str], wardrobe: list[WardrobeItemInput]) -> bool:
    if any(r.mode == "require" and r.field == "category" and r.value == "outerwear" for r in rules):
        return True
    if any(r.mode == "require" and r.category == "outerwear" for r in rules):
        return True
    return any(it.id in pinned_ids and it.cat == "outerwear" for it in wardrobe)


def filter_wardrobe_for_day(wardrobe: list[WardrobeItemInput], day: DayPlanInput) -> DayFilterResult:
    """Apply hard rules, gender fit, hot-weather safety, and progressive soft relaxation."""
    effective_rules, dc_colors, conflict_notes = resolve_day_conflicts(day)
    pinned = set(day.pinnedItemIds)
    allow_hot_outer = _has_explicit_outerwear_require(effective_rules, pinned, wardrobe)
    temp_max = day.weather.tempMaxC

    def run_pass(relax_colors: bool, relax_non_color_rules: bool) -> tuple[list[WardrobeItemInput], list[DroppedItemAudit]]:
        kept: list[WardrobeItemInput] = []
        dropped: list[DroppedItemAudit] = []

        for it in wardrobe:
            reasons: list[str] = []
            if it.cat == "unknown":
                reasons.append("Chưa rõ nhóm đồ")
            elif it.cat == "accessory":
                reasons.append("Bỏ qua nhóm phụ kiện trong Lõi AI")
            elif it.id not in pinned:
                # Gender preference (protects legacy items with empty lifeTags)
                if day.genderPreference == "men" and "womenswear" in it.lifeTags:
                    reasons.append("Không hợp tủ đồ nam")
                elif day.genderPreference == "women" and "menswear" in it.lifeTags:
                    reasons.append("Không hợp tủ đồ nữ")

                # Hot weather safety guard (>33C) stays strict
                if temp_max > 33.0:
                    if it.weatherWeight == "heavy" or "wind_cold_shield" in it.lifeTags:
                        reasons.append("Rào nóng >33°C (đồ dày/giữ ấm)")
                    if it.cat == "outerwear" and not allow_hot_outer:
                        reasons.append("Rào nóng >33°C (áo khoác)")

                # Generalized exclude rules
                for r in effective_rules:
                    if r.mode != "exclude":
                        continue
                    if r.category != "all" and r.category != it.cat:
                        continue
                    if r.field == "colors" and relax_colors:
                        continue
                    if r.field != "colors" and relax_non_color_rules:
                        continue
                    # Legacy protection: never drop an old item with empty lifeTags for a lifeTags exclusion
                    if r.field == "lifeTags" and len(it.lifeTags) == 0:
                        continue
                    if item_matches_field(it, r.field, r.value):
                        reasons.append(f"Loại theo luật ({r.field}={r.value})")

                # Dress code colors on primary garment slots
                if not relax_colors and dc_colors and it.cat in PRIMARY_DRESS_CODE_CATS:
                    item_colors = {c.lower() for c in it.colors}
                    if not any(c in dc_colors for c in item_colors):
                        reasons.append("Ngoài bảng màu Dress code")

            if reasons:
                dropped.append(DroppedItemAudit(id=it.id, name=it.name, reasons=reasons))
            else:
                kept.append(it)
        return kept, dropped

    kept, dropped = run_pass(relax_colors=False, relax_non_color_rules=False)
    if can_make_any_outfit(kept):
        return DayFilterResult(kept, dropped, effective_rules, dc_colors, conflict_notes, False, None, False)

    # Soft relax level 1: relax colors & dress code, keep safety/lifeTags rules
    kept, dropped = run_pass(relax_colors=True, relax_non_color_rules=False)
    if can_make_any_outfit(kept):
        return DayFilterResult(
            kept,
            dropped,
            effective_rules,
            dc_colors,
            conflict_notes,
            True,
            "Lọc cứng làm tủ không đủ ghép 1 bộ hoàn chỉnh. Đã nới mềm điều kiện màu sang điểm trừ nặng và giữ nguyên rào an toàn.",
            True,
        )

    # Soft relax level 2: relax non-color rules as well, keeping gender and >33C heat guard
    kept, dropped = run_pass(relax_colors=True, relax_non_color_rules=True)
    return DayFilterResult(
        kept,
        dropped,
        effective_rules,
        dc_colors,
        conflict_notes,
        True,
        "Điều kiện lọc quá chặt so với tủ hiện tại. Đã nới mềm điều kiện phụ sang điểm trừ và giữ rào an toàn thời tiết.",
        False,
    )


def _score_item_weather_hint(item: WardrobeItemInput, w: WeatherInput) -> float:
    score = 0.0
    if w.tempMaxC > 33.0:
        if item.weatherWeight == "light" or "breathable_hot" in item.lifeTags:
            score += 0.08
    if w.tempMinC <= 17.0:
        if item.cat == "outerwear" or "wind_cold_shield" in item.lifeTags or item.weatherWeight in ("medium", "heavy"):
            score += 0.08
    if w.tempMaxC - w.tempMinC >= 8.0 and "easy_layering" in item.lifeTags:
        score += 0.06
    if w.rainProb >= 50:
        if "rain_sensitive" in item.lifeTags:
            score -= 0.14
        if "rain_friendly" in item.lifeTags:
            score += 0.06
    if w.uvMax >= 8.0 and ("sun_uv_shield" in item.lifeTags or "breathable_hot" in item.lifeTags):
        score += 0.04
    return score


def _score_soft_preferences(items: list[WardrobeItemInput], prefs: list[SoftPreferenceInput]) -> float:
    if not prefs:
        return 0.0
    delta = 0.0
    for p in prefs:
        matched = any(item_matches_field(it, p.field, p.value) for it in items)
        if matched:
            delta += p.weight if p.direction == "prefer" else -p.weight
    return float(np.clip(delta, -0.18, 0.18))


def prune_items_for_combos(
    kept_items: list[WardrobeItemInput],
    day: DayPlanInput,
    emb_map: dict[str, np.ndarray],
    query_vec: np.ndarray,
    protected_ids: set[str],
) -> list[WardrobeItemInput]:
    """Keep top candidates per slot so 200-item wardrobes always solve well under 1s."""
    must_keep = set(day.pinnedItemIds) | protected_ids

    def item_rank(it: WardrobeItemInput) -> float:
        cos = float(np.dot(emb_map[it.id], query_vec))
        sig_hint = float(np.clip(0.78 + cos * 0.18, 0.60, 0.96)) * 0.25
        w_hint = _score_item_weather_hint(it, day.weather)
        pref_hint = _score_soft_preferences([it], day.softPreferences)
        mem_hint = it.styleMemoryScore * 0.08 + min(20, it.lastWornDays) / 20.0 * 0.05
        return sig_hint + w_hint + pref_hint + mem_hint

    buckets: dict[str, list[WardrobeItemInput]] = {"top": [], "bottom": [], "dress": [], "shoes": [], "outerwear": []}
    for it in kept_items:
        key = "bottom" if it.cat in ("pants", "skirt") else it.cat
        if key in buckets:
            buckets[key].append(it)

    pruned: list[WardrobeItemInput] = []
    for key, items in buckets.items():
        cap = _CATEGORY_CAPS[key]
        pinned_group = [i for i in items if i.id in must_keep]
        rest = sorted((i for i in items if i.id not in must_keep), key=item_rank, reverse=True)
        slots_left = max(0, cap - len(pinned_group))
        pruned.extend(pinned_group)
        pruned.extend(rest[:slots_left])
    return pruned


def _heuristic_cp(items: list[WardrobeItemInput]) -> float:
    top = next((i for i in items if i.cat in ("top", "dress")), None)
    bot = next((i for i in items if i.cat in ("pants", "skirt")), None)
    outer = next((i for i in items if i.cat == "outerwear"), None)

    cp = 0.82
    if top and bot:
        top_c = {c.lower() for c in top.colors}
        bot_c = {c.lower() for c in bot.colors}
        has_neutral = bool((top_c & NEUTRAL_COLORS) or (bot_c & NEUTRAL_COLORS))
        cp += 0.08 if has_neutral else -0.04
        if top.colors and bot.colors and top.colors[0].lower() == bot.colors[0].lower():
            if top.colors[0].lower() not in ("black", "white", "beige"):
                cp -= 0.06
        if ("beige" in top_c and "brown" in bot_c) or ("white" in top_c and "beige" in bot_c):
            cp += 0.05
    if top and top.cat == "dress":
        cp += 0.07
    if outer:
        if outer.formality == "formal" and top and "lounge_street_hoodie" in top.lifeTags:
            cp -= 0.18
        elif any(c.lower() in NEUTRAL_COLORS for c in outer.colors):
            cp += 0.04
    return float(np.clip(cp, 0.35, 0.98))


def _score_weather_4_metrics(items: list[WardrobeItemInput], w: WeatherInput) -> float:
    sc = 0.85
    if w.tempMaxC > 33.0:
        if all(i.weatherWeight == "light" or "breathable_hot" in i.lifeTags for i in items):
            sc += 0.08
        elif any(i.weatherWeight == "heavy" for i in items):
            sc -= 0.08
    if w.tempMinC <= 17.0:
        has_outer = any(i.cat == "outerwear" for i in items)
        if not has_outer:
            return 0.40
        sc += 0.10
        if any("wind_cold_shield" in i.lifeTags or i.weatherWeight in ("medium", "heavy") for i in items):
            sc += 0.04
    if w.tempMaxC - w.tempMinC >= 8.0 and w.tempMinC <= 20.0:
        if any(i.cat == "outerwear" and "easy_layering" in i.lifeTags for i in items):
            sc += 0.08
    if w.rainProb >= 50:
        for i in items:
            if "rain_sensitive" in i.lifeTags:
                sc -= 0.14
            if "rain_friendly" in i.lifeTags:
                sc += 0.05
    if w.uvMax >= 8.0:
        if any("sun_uv_shield" in i.lifeTags or "breathable_hot" in i.lifeTags for i in items):
            sc += 0.05
    return float(np.clip(sc, 0.30, 0.99))


def _satisfies_require_rule(arr: list[WardrobeItemInput], rule: OutfitRuleInput) -> bool:
    for it in arr:
        if rule.category != "all" and it.cat != rule.category:
            continue
        if item_matches_field(it, rule.field, rule.value):
            return True
    return False


def build_day_candidates(
    day: DayPlanInput,
    filter_res: DayFilterResult,
    emb_map: dict[str, np.ndarray],
    query_vec: np.ndarray,
    scorer: OutfitScorerAdapter,
    day2_rotation: bool,
    protected_ids: set[str] | None = None,
) -> list[OutfitCandidateResult]:
    """Build pruned combos for a day, score CP+SigLIP+Weather+Memory, and sort descending."""
    pool_items = prune_items_for_combos(
        filter_res.kept_items, day, emb_map, query_vec, protected_ids or set()
    )
    tops = [i for i in pool_items if i.cat == "top"]
    bots = [i for i in pool_items if i.cat in ("pants", "skirt")]
    dresses = [i for i in pool_items if i.cat == "dress"]
    shoes = [i for i in pool_items if i.cat == "shoes"]
    outers = [i for i in pool_items if i.cat == "outerwear"]

    pinned = set(day.pinnedItemIds)
    allow_hot_outer = _has_explicit_outerwear_require(filter_res.effective_rules, pinned, pool_items)
    shoe_opts: list[WardrobeItemInput | None] = list(shoes) if shoes else [None]
    if day.weather.tempMaxC > 33.0 and not allow_hot_outer:
        outer_opts: list[WardrobeItemInput | None] = [None]
    elif day.weather.tempMinC <= 17.0 and outers:
        outer_opts = list(outers)
    else:
        outer_opts = [None, *outers]

    raw_combos: list[list[WardrobeItemInput]] = []
    for t in tops:
        for b in bots:
            for s in shoe_opts:
                for o in outer_opts:
                    arr = [x for x in (t, b, s, o) if x is not None]
                    if not pinned or pinned.issubset({x.id for x in arr}):
                        raw_combos.append(arr)

    for d in dresses:
        for s in shoe_opts:
            for o in outer_opts:
                arr = [x for x in (d, s, o) if x is not None]
                if not pinned or pinned.issubset({x.id for x in arr}):
                    raw_combos.append(arr)

    if not raw_combos:
        return []

    require_rules = [r for r in filter_res.effective_rules if r.mode == "require"]
    if require_rules:
        strict_combos = [c for c in raw_combos if all(_satisfies_require_rule(c, r) for r in require_rules)]
        combos = strict_combos if strict_combos else raw_combos
        require_relaxed = len(strict_combos) == 0
    else:
        combos = raw_combos
        require_relaxed = False

    item_sig_map = {
        it.id: float(np.clip(0.78 + float(np.dot(emb_map[it.id], query_vec)) * 0.18, 0.60, 0.96))
        for it in pool_items
    }
    batch_embs = [np.stack([emb_map[x.id] for x in arr], axis=0) for arr in combos]
    batch_cats = [[CATEGORY_TO_ID.get(x.cat, 7) for x in arr] for arr in combos]
    trained_cp_scores = scorer.score_compatibility_batch(batch_embs, batch_cats)

    banned_colors = {
        r.value
        for r in filter_res.effective_rules
        if r.mode == "exclude" and r.field == "colors" and r.category in ("all", "top", "pants", "skirt", "dress")
    }
    dc_colors = set(filter_res.effective_dress_code_colors)

    results: list[OutfitCandidateResult] = []
    for idx, arr in enumerate(combos):
        cp = trained_cp_scores[idx] if trained_cp_scores is not None else _heuristic_cp(arr)
        avg_sig = sum(item_sig_map[x.id] for x in arr) / max(1, len(arr))
        sig = float(np.clip(0.50 * avg_sig + 0.40 + _score_soft_preferences(arr, day.softPreferences), 0.35, 0.98))
        weather_sc = _score_weather_4_metrics(arr, day.weather)

        avg_recency = sum(min(20, x.lastWornDays) for x in arr) / max(1, len(arr))
        avg_mem = sum(x.styleMemoryScore for x in arr) / max(1, len(arr))
        mem_sc = 0.72 + (avg_recency / 20.0) * 0.18 + avg_mem * 0.08
        if day2_rotation:
            mem_sc += -0.15 if any(x.lastWornDays <= 3 for x in arr) else 0.10
        mem_sc = float(np.clip(mem_sc, 0.35, 0.98))

        penalty = 0.0
        if filter_res.soft_relaxed:
            for x in arr:
                x_colors = {c.lower() for c in x.colors}
                if any(c in banned_colors for c in x_colors):
                    penalty += 0.18
                if dc_colors and x.cat in PRIMARY_DRESS_CODE_CATS and not any(c in dc_colors for c in x_colors):
                    penalty += 0.10
        elif dc_colors:
            for x in arr:
                if x.cat == "shoes" and not any(c.lower() in dc_colors for c in x.colors):
                    penalty += 0.02

        if require_relaxed:
            missing_req = sum(1 for r in require_rules if not _satisfies_require_rule(arr, r))
            penalty += 0.20 * missing_req

        total = float(np.clip(0.55 * cp + 0.25 * sig + 0.10 * weather_sc + 0.10 * mem_sc - penalty, 0.35, 0.99))
        results.append(
            OutfitCandidateResult(
                itemIds=[x.id for x in arr],
                itemNames=[x.name for x in arr],
                scores=ScoreBreakdown(
                    cp=round(cp, 4),
                    siglip=round(sig, 4),
                    weather=round(weather_sc, 4),
                    memory=round(mem_sc, 4),
                    penalty=round(penalty, 4),
                    total=round(total, 4),
                ),
            )
        )

    results.sort(key=lambda r: r.scores.total, reverse=True)
    return results
