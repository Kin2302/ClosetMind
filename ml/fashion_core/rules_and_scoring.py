"""Generalized rule filtering, conflict resolution, 200-item pruning, and 5-pillar scoring."""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .model import CATEGORY_TO_ID, OutfitScorerAdapter
from .ruleset import (
    get_weights,
    item_matches_keyword,
    occasion_allows_item,
    score_codebook_rules,
)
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
_CATEGORY_CAPS: dict[str, int] = {"top": 10, "bottom": 8, "dress": 5, "shoes": 5, "outerwear": 4}
_HOT_GUARD_TEMP_C = 28.0
_EXTREME_HOT_TEMP_C = 33.0
_MAX_CORE_CANDIDATES = 48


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
    if field == "keyword":
        return item_matches_keyword(item, value)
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

    def run_pass(
        relax_colors: bool,
        relax_non_color_rules: bool,
        relax_occasion: bool = False,
        enforce_hot_guard: bool = True,
    ) -> tuple[list[WardrobeItemInput], list[DroppedItemAudit]]:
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

                # Hot weather safety guard (>=28C) stays strict when wardrobe has breathable items
                if enforce_hot_guard and temp_max >= _HOT_GUARD_TEMP_C:
                    if it.weatherWeight == "heavy" or "wind_cold_shield" in it.lifeTags:
                        reasons.append("Rào nóng >=28°C (đồ dày/giữ ấm)")
                    if it.cat == "outerwear" and not allow_hot_outer:
                        reasons.append("Rào nóng >=28°C (áo khoác)")

                # Progressive occasion filter (Tier 1; relaxed in Tier 2)
                if not relax_occasion:
                    occ_ok, occ_reason = occasion_allows_item(it, day.occasion)
                    if not occ_ok and occ_reason:
                        reasons.append(occ_reason)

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

    kept, dropped = run_pass(relax_colors=False, relax_non_color_rules=False, relax_occasion=False)
    if can_make_any_outfit(kept):
        return DayFilterResult(kept, dropped, effective_rules, dc_colors, conflict_notes, False, None, False)

    # Soft relax level 1: relax occasion & colors/dress code, keep safety + explicit non-color hard rules
    kept, dropped = run_pass(relax_colors=True, relax_non_color_rules=False, relax_occasion=True)
    if can_make_any_outfit(kept):
        return DayFilterResult(
            kept,
            dropped,
            effective_rules,
            dc_colors,
            conflict_notes,
            True,
            "Lọc cứng làm tủ không đủ ghép 1 bộ hoàn chỉnh. Đã nới mềm điều kiện màu/dịp sang điểm trừ và giữ nguyên rào an toàn.",
            True,
        )

    # Soft relax level 2: relax non-color rules as well, keeping gender and >=28C heat guard
    kept, dropped = run_pass(relax_colors=True, relax_non_color_rules=True, relax_occasion=True)
    if can_make_any_outfit(kept) or temp_max > _EXTREME_HOT_TEMP_C:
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

    # Safety fallback for tiny wardrobes with only heavy items at 28-33C
    kept, dropped = run_pass(relax_colors=True, relax_non_color_rules=True, relax_occasion=True, enforce_hot_guard=False)
    return DayFilterResult(
        kept,
        dropped,
        effective_rules,
        dc_colors,
        conflict_notes,
        True,
        "Tủ hiện ít món nhẹ cho trời nóng, hệ thống tạm nới điều kiện để vẫn ghép đủ bộ.",
        False,
    )


def _slot_key(cat: str) -> str:
    return "bottom" if cat in ("pants", "skirt") else cat


def _compute_relative_siglip_map(
    items: list[WardrobeItemInput],
    emb_map: dict[str, np.ndarray],
    query_vec: np.ndarray,
    slot_query_vecs: dict[str, np.ndarray] | None = None,
) -> dict[str, float]:
    """Normalize FashionSigLIP cosine similarity independently within each category slot."""
    if not items:
        return {}

    buckets: dict[str, list[WardrobeItemInput]] = {}
    for it in items:
        buckets.setdefault(_slot_key(it.cat), []).append(it)

    result: dict[str, float] = {}
    for slot, slot_items in buckets.items():
        q_vec = slot_query_vecs.get(slot, query_vec) if slot_query_vecs else query_vec
        raw_cos = {it.id: float(np.dot(emb_map[it.id], q_vec)) for it in slot_items}
        cos_min = min(raw_cos.values())
        cos_max = max(raw_cos.values())
        spread = max(cos_max - cos_min, 0.08)
        for it in slot_items:
            result[it.id] = float(np.clip(0.45 + 0.50 * (raw_cos[it.id] - cos_min) / spread, 0.45, 0.95))
    return result


def _score_item_weather_hint(item: WardrobeItemInput, w: WeatherInput) -> float:
    score = 0.0
    if w.tempMaxC >= _HOT_GUARD_TEMP_C:
        if item.weatherWeight == "light" or "breathable_hot" in item.lifeTags:
            score += 0.08
        if item.weatherWeight == "heavy" or "wind_cold_shield" in item.lifeTags:
            score -= 0.16
    elif 22.0 <= w.tempMaxC < _HOT_GUARD_TEMP_C and w.tempMinC > 19.0:
        if item.weatherWeight == "heavy" or (item.cat == "outerwear" and "wind_cold_shield" in item.lifeTags):
            score -= 0.16
    if w.tempMinC <= 18.0:
        if item.cat == "outerwear" or "wind_cold_shield" in item.lifeTags or item.weatherWeight in ("medium", "heavy"):
            score += 0.10
    if w.tempMaxC - w.tempMinC >= 8.0 and "easy_layering" in item.lifeTags:
        score += 0.06
    if w.rainProb >= 50:
        if "rain_sensitive" in item.lifeTags:
            score -= 0.16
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
    slot_query_vecs: dict[str, np.ndarray] | None = None,
) -> list[WardrobeItemInput]:
    """Keep top candidates per slot so 200-item wardrobes always solve well under 1s."""
    must_keep = set(day.pinnedItemIds) | protected_ids
    rel_sig_map = _compute_relative_siglip_map(kept_items, emb_map, query_vec, slot_query_vecs)

    def item_rank(it: WardrobeItemInput) -> float:
        sig_hint = rel_sig_map.get(it.id, 0.70) * 0.70
        w_hint = _score_item_weather_hint(it, day.weather)
        pref_hint = _score_soft_preferences([it], day.softPreferences)
        mem_hint = it.styleMemoryScore * 0.06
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
    if w.tempMaxC >= _HOT_GUARD_TEMP_C:
        if all(i.weatherWeight == "light" or "breathable_hot" in i.lifeTags for i in items):
            sc += 0.08
        elif any(i.weatherWeight == "heavy" or "wind_cold_shield" in i.lifeTags for i in items):
            sc -= 0.18
    elif 22.0 <= w.tempMaxC < _HOT_GUARD_TEMP_C and w.tempMinC > 19.0:
        if any(i.weatherWeight == "heavy" for i in items):
            sc -= 0.18
    if w.tempMinC <= 18.0:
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
                sc -= 0.16
            if "rain_friendly" in i.lifeTags:
                sc += 0.06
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
    slot_query_vecs: dict[str, np.ndarray] | None = None,
) -> list[OutfitCandidateResult]:
    """Two-stage AI selection: Stage 1 scores 4 core categories; Stage 2 attaches shoes and weather-gated outerwear."""
    pool_items = prune_items_for_combos(
        filter_res.kept_items, day, emb_map, query_vec, protected_ids or set(), slot_query_vecs
    )
    tops = [i for i in pool_items if i.cat == "top"]
    bots = [i for i in pool_items if i.cat in ("pants", "skirt")]
    dresses = [i for i in pool_items if i.cat == "dress"]
    shoes = [i for i in pool_items if i.cat == "shoes"]
    outers = [i for i in pool_items if i.cat == "outerwear"]

    if not pool_items:
        return []

    pinned = set(day.pinnedItemIds)
    core_ids = {x.id for x in (*tops, *bots, *dresses)}
    core_pinned = {pid for pid in pinned if pid in core_ids}
    pinned_shoes = [s for s in shoes if s.id in pinned]
    pinned_outers = [o for o in outers if o.id in pinned]

    # Stage 1: build & score core outfits (top+bottom and dress)
    core_combos: list[list[WardrobeItemInput]] = []
    for t in tops:
        for b in bots:
            arr = [t, b]
            if not core_pinned or core_pinned.issubset({x.id for x in arr}):
                core_combos.append(arr)
    for d in dresses:
        arr = [d]
        if not core_pinned or core_pinned.issubset({x.id for x in arr}):
            core_combos.append(arr)

    if not core_combos:
        return []

    item_sig_map = _compute_relative_siglip_map(pool_items, emb_map, query_vec, slot_query_vecs)
    weights = get_weights()
    pair_indices = [idx for idx, arr in enumerate(core_combos) if len(arr) >= 2]
    pair_cp_map: dict[int, float] = {}
    if pair_indices:
        pair_embs = [np.stack([emb_map[x.id] for x in core_combos[idx]], axis=0) for idx in pair_indices]
        pair_cats = [[CATEGORY_TO_ID.get(x.cat, 7) for x in core_combos[idx]] for idx in pair_indices]
        pair_scores = scorer.score_compatibility_batch(pair_embs, pair_cats)
        for pos, idx in enumerate(pair_indices):
            pair_cp_map[idx] = (
                pair_scores[pos] if pair_scores is not None else _heuristic_cp(core_combos[idx])
            )
        dress_cp_baseline = float(np.clip(np.median(list(pair_cp_map.values())), 0.68, 0.84))
    else:
        dress_cp_baseline = 0.76

    core_ranked: list[tuple[float, float, list[WardrobeItemInput]]] = []
    for idx, arr in enumerate(core_combos):
        cp_core = pair_cp_map.get(idx, dress_cp_baseline)
        sig_core = float(
            np.clip(
                sum(item_sig_map[x.id] for x in arr) / len(arr)
                + _score_soft_preferences(arr, day.softPreferences),
                0.35,
                0.98,
            )
        )
        w_core = 0.85 + sum(_score_item_weather_hint(x, day.weather) for x in arr) / len(arr)
        mem_core = 0.80 + (sum(x.styleMemoryScore for x in arr) / len(arr)) * 0.12
        rules_core = score_codebook_rules(arr, day)
        prelim = (
            weights["cp"] * cp_core
            + weights["siglip"] * sig_core
            + weights["rules"] * rules_core
            + weights["weather"] * w_core
            + weights["memory"] * mem_core
        )
        core_ranked.append((prelim, cp_core, arr))

    core_ranked.sort(key=lambda x: x[0], reverse=True)
    selected_cores = core_ranked[:_MAX_CORE_CANDIDATES]

    # Stage 2a: AI-assisted shoe attachment
    shoe_req_rules = [r for r in filter_res.effective_rules if r.mode == "require" and r.category == "shoes"]
    if pinned_shoes:
        shoe_candidates = pinned_shoes[:1]
    elif shoe_req_rules:
        matched_shoes = [s for s in shoes if all(_satisfies_require_rule([s], r) for r in shoe_req_rules)]
        shoe_candidates = matched_shoes if matched_shoes else shoes
    else:
        shoe_candidates = shoes

    stage2_items: list[tuple[float, list[WardrobeItemInput]]] = []
    if shoe_candidates:
        shoe_combos = [[*arr, s] for _, _, arr in selected_cores for s in shoe_candidates]
        s_embs = [np.stack([emb_map[x.id] for x in c], axis=0) for c in shoe_combos]
        s_cats = [[CATEGORY_TO_ID.get(x.cat, 7) for x in c] for c in shoe_combos]
        s_cp_scores = scorer.score_compatibility_batch(s_embs, s_cats)

        n_shoes = len(shoe_candidates)
        keep_shoes = 1 if (pinned_shoes or n_shoes <= 1) else 2
        for c_idx, (_, cp_core, arr) in enumerate(selected_cores):
            shoe_scored: list[tuple[float, list[WardrobeItemInput]]] = []
            for s_idx, s in enumerate(shoe_candidates):
                flat_idx = c_idx * n_shoes + s_idx
                cp_s = s_cp_scores[flat_idx] if s_cp_scores is not None else _heuristic_cp([*arr, s])
                shoe_fit = (
                    0.55 * item_sig_map[s.id]
                    + 0.30 * cp_s
                    + _score_item_weather_hint(s, day.weather)
                    + _score_soft_preferences([s], day.softPreferences)
                    + s.styleMemoryScore * 0.05
                )
                shoe_scored.append((shoe_fit, [*arr, s]))
            shoe_scored.sort(key=lambda x: x[0], reverse=True)
            for _, combo in shoe_scored[:keep_shoes]:
                stage2_items.append((cp_core, combo))
    else:
        stage2_items = [(cp_core, arr) for _, cp_core, arr in selected_cores]

    # Stage 2b: conditional AI-assisted outerwear attachment
    allow_hot_outer = _has_explicit_outerwear_require(filter_res.effective_rules, pinned, pool_items)
    outer_req_rules = [r for r in filter_res.effective_rules if r.mode == "require" and r.category == "outerwear"]
    need_outer = (
        day.weather.tempMinC <= 18.0
        or allow_hot_outer
        or (day.weather.tempMaxC - day.weather.tempMinC >= 8.0 and day.weather.tempMinC <= 20.0)
    )

    final_combos: list[tuple[float, list[WardrobeItemInput]]] = []
    if pinned_outers:
        p_out = pinned_outers[0]
        final_combos = [(cp_core, [*arr, p_out]) for cp_core, arr in stage2_items]
    elif outers and (need_outer or day.weather.tempMaxC < _HOT_GUARD_TEMP_C):
        if outer_req_rules:
            matched_outers = [o for o in outers if all(_satisfies_require_rule([o], r) for r in outer_req_rules)]
            outer_candidates = matched_outers if matched_outers else outers
        elif need_outer:
            outer_candidates = outers
        else:
            # Mild 22-27C weather: consider light/medium outerwear only (unless tempMinC <= 19)
            mild_outers = [o for o in outers if o.weatherWeight != "heavy" or day.weather.tempMinC <= 19.0]
            outer_candidates = mild_outers if mild_outers else outers

        outer_combos = [[*arr, o] for _, arr in stage2_items for o in outer_candidates]
        o_embs = [np.stack([emb_map[x.id] for x in c], axis=0) for c in outer_combos]
        o_cats = [[CATEGORY_TO_ID.get(x.cat, 7) for x in c] for c in outer_combos]
        o_cp_scores = scorer.score_compatibility_batch(o_embs, o_cats)

        n_outers = len(outer_candidates)
        for c_idx, (cp_core, arr) in enumerate(stage2_items):
            avg_core_sig = sum(item_sig_map[x.id] for x in arr if x.cat != "shoes") / max(
                1, sum(1 for x in arr if x.cat != "shoes")
            )
            best_outer_score = -1e9
            best_outer: WardrobeItemInput | None = None
            best_cp_outer = cp_core
            for o_idx, o in enumerate(outer_candidates):
                flat_idx = c_idx * n_outers + o_idx
                cp_o = o_cp_scores[flat_idx] if o_cp_scores is not None else _heuristic_cp([*arr, o])
                o_score = (
                    0.50 * item_sig_map[o.id]
                    + 0.35 * cp_o
                    + _score_item_weather_hint(o, day.weather)
                    + _score_soft_preferences([o], day.softPreferences)
                )
                if o_score > best_outer_score:
                    best_outer_score = o_score
                    best_outer = o
                    best_cp_outer = cp_o

            if best_outer is not None and (
                need_outer
                or (item_sig_map[best_outer.id] >= avg_core_sig + 0.03 and best_cp_outer >= cp_core)
            ):
                final_combos.append((cp_core, [*arr, best_outer]))
            else:
                final_combos.append((cp_core, arr))
    else:
        final_combos = stage2_items

    require_rules = [r for r in filter_res.effective_rules if r.mode == "require"]
    if require_rules:
        strict_combos = [(cp_c, c) for cp_c, c in final_combos if all(_satisfies_require_rule(c, r) for r in require_rules)]
        chosen_combos = strict_combos if strict_combos else final_combos
        require_relaxed = len(strict_combos) == 0
    else:
        chosen_combos = final_combos
        require_relaxed = False

    batch_embs = [np.stack([emb_map[x.id] for x in arr], axis=0) for _, arr in chosen_combos]
    batch_cats = [[CATEGORY_TO_ID.get(x.cat, 7) for x in arr] for _, arr in chosen_combos]
    full_cp_scores = scorer.score_compatibility_batch(batch_embs, batch_cats)

    banned_colors = {
        r.value
        for r in filter_res.effective_rules
        if r.mode == "exclude" and r.field == "colors" and r.category in ("all", "top", "pants", "skirt", "dress")
    }
    dc_colors = set(filter_res.effective_dress_code_colors)

    results: list[OutfitCandidateResult] = []
    seen_keys: set[str] = set()
    for idx, (cp_core, arr) in enumerate(chosen_combos):
        k = outfit_key([x.id for x in arr])
        if k in seen_keys:
            continue
        seen_keys.add(k)

        cp_full = full_cp_scores[idx] if full_cp_scores is not None else _heuristic_cp(arr)
        is_single_dress = any(x.cat == "dress" for x in arr)
        cp = (0.40 * cp_core + 0.60 * cp_full) if (is_single_dress and len(arr) > 1) else (0.70 * cp_core + 0.30 * cp_full)

        avg_sig = sum(item_sig_map[x.id] for x in arr) / max(1, len(arr))
        sig = float(np.clip(avg_sig + _score_soft_preferences(arr, day.softPreferences), 0.35, 0.98))
        rules_sc = score_codebook_rules(arr, day)
        weather_sc = _score_weather_4_metrics(arr, day.weather)

        avg_recency = sum(min(20, x.lastWornDays) for x in arr) / max(1, len(arr))
        avg_mem = sum(x.styleMemoryScore for x in arr) / max(1, len(arr))
        mem_sc = 0.80 + avg_mem * 0.12 + (avg_recency / 20.0) * 0.04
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

        total = float(
            np.clip(
                weights["cp"] * cp
                + weights["siglip"] * sig
                + weights["rules"] * rules_sc
                + weights["weather"] * weather_sc
                + weights["memory"] * mem_sc
                - penalty,
                0.35,
                0.99,
            )
        )
        results.append(
            OutfitCandidateResult(
                itemIds=[x.id for x in arr],
                itemNames=[x.name for x in arr],
                scores=ScoreBreakdown(
                    cp=round(cp, 4),
                    siglip=round(sig, 4),
                    rules=round(rules_sc, 4),
                    weather=round(weather_sc, 4),
                    memory=round(mem_sc, 4),
                    penalty=round(penalty, 4),
                    total=round(total, 4),
                ),
            )
        )

    results.sort(key=lambda r: r.scores.total, reverse=True)
    return results
