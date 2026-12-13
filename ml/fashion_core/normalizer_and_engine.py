"""5-group hard filter, conflict resolver, 4-component scorer, and 4a/4b/4c+CIR solvers."""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .model import (
    CATEGORY_TO_ID,
    OutfitScorerAdapter,
    dequantize_embedding_int8,
    deterministic_text_embedding,
    quantize_embedding_int8,
)
from .schemas import (
    DayContextInput,
    DebugAudit,
    DroppedItemAudit,
    MissingItemCIR,
    OutfitCandidateResult,
    RecommendRequest,
    RecommendResponse,
    ScoreBreakdown,
    TravelPlanResult,
    WardrobeItemInput,
    WeeklyDayResult,
)

NEUTRAL_COLORS = {"white", "beige", "black", "gray", "brown"}


@dataclass
class _EvaluatedItem:
    item: WardrobeItemInput
    embedding: np.ndarray
    kept: bool
    reasons: list[str]


def _resolve_item_embedding(item: WardrobeItemInput) -> np.ndarray:
    if item.embeddingInt8Base64 and item.scale:
        return dequantize_embedding_int8(item.embeddingInt8Base64, item.scale)
    label = item.enLabel or f"{item.name} {item.cat} {' '.join(item.colors)} {item.formality} {item.weight}"
    return deterministic_text_embedding(label)


def _can_make_any_outfit(items: list[WardrobeItemInput]) -> bool:
    has_top = any(i.cat == "top" for i in items)
    has_bot = any(i.cat in ("pants", "skirt") for i in items)
    has_dress = any(i.cat == "dress" for i in items)
    has_shoes = any(i.cat == "shoes" for i in items)
    return (has_top and has_bot) or (has_dress and has_shoes)


def _outfit_key(items: list[WardrobeItemInput]) -> str:
    return "|".join(sorted(i.id for i in items))


def _main_top_id(items: list[WardrobeItemInput]) -> str | None:
    for it in items:
        if it.cat in ("top", "dress"):
            return it.id
    return None


def _main_bot_id(items: list[WardrobeItemInput]) -> str | None:
    for it in items:
        if it.cat in ("pants", "skirt"):
            return it.id
    return None


class FashionRecommendationEngine:
    """Stateless recommendation engine combining hard rules with FashionSigLIP + OutfitTransformer."""

    def __init__(self, scorer: OutfitScorerAdapter | None = None) -> None:
        self.scorer = scorer or OutfitScorerAdapter()

    def recommend(self, req: RecommendRequest) -> RecommendResponse:
        hc = req.hardConstraints
        banned = {c.lower() for c in hc.bannedColors}
        pinned = set(hc.pinnedItemIds)
        dc_colors = [c.lower() for c in hc.dressCodeColors]

        # Conflict detection: bannedColors always overrides dress code if they overlap
        conflict_notes: list[str] = []
        overlap = [c for c in dc_colors if c in banned]
        if overlap:
            dc_colors = [c for c in dc_colors if c not in banned]
            conflict_notes.append(
                f"Phát hiện mâu thuẫn: Lệnh cấm màu ({', '.join(overlap)}) trùng với Dress code "
                f"{hc.dressCodeName or ''}. Hệ thống ưu tiên lệnh cấm màu và giữ các màu còn lại."
            )

        raw_items = [
            it for it in req.wardrobe
            if (not hc.pack or not it.packs or hc.pack in it.packs)
        ]
        if not raw_items:
            raw_items = list(req.wardrobe)

        temp_c = req.context.tempC
        emb_map = {it.id: _resolve_item_embedding(it) for it in raw_items}

        def evaluate_filter(allow_soft_relax: bool) -> list[_EvaluatedItem]:
            out: list[_EvaluatedItem] = []
            for it in raw_items:
                reasons: list[str] = []
                is_pinned = it.id in pinned
                item_colors = {c.lower() for c in it.colors}

                if not is_pinned and not allow_soft_relax:
                    bad_colors = [c for c in item_colors if c in banned]
                    if bad_colors:
                        reasons.append(f"Cấm màu: {', '.join(sorted(bad_colors))}")
                    if dc_colors and it.cat in ("top", "pants", "skirt", "dress"):
                        if not any(c in dc_colors for c in item_colors):
                            reasons.append("Ngoài bảng màu Dress code")

                # Safety & venue guards remain strict even under soft relax
                if not is_pinned:
                    if hc.presentationMode and (it.isHoodie or it.isShort):
                        reasons.append("Không hợp chuẩn thuyết trình")
                    if hc.modestRequired and it.isShort:
                        reasons.append("Không đạt chuẩn kín đáo Chùa/Miếu")
                    if temp_c > 33.0 and it.weight == "heavy":
                        reasons.append("Rào nóng >33°C (đồ dày)")
                    if temp_c > 33.0 and it.cat == "outerwear" and not hc.presentationMode:
                        reasons.append("Rào nóng >33°C (áo khoác)")

                out.append(
                    _EvaluatedItem(
                        item=it,
                        embedding=emb_map[it.id],
                        kept=(len(reasons) == 0),
                        reasons=reasons,
                    )
                )
            return out

        evaluated = evaluate_filter(allow_soft_relax=False)
        kept_eval = [e for e in evaluated if e.kept]
        soft_relaxed = False
        soft_relax_note = None

        if not _can_make_any_outfit([e.item for e in kept_eval]):
            soft_relaxed = True
            evaluated = evaluate_filter(allow_soft_relax=True)
            kept_eval = [e for e in evaluated if e.kept]
            soft_relax_note = (
                "Lọc cứng làm tủ không đủ ghép 1 bộ hoàn chỉnh. Đã nới mềm điều kiện màu "
                "sang điểm trừ nặng và giữ nguyên rào an toàn thời tiết / kín đáo."
            )

        kept_items = [e.item for e in kept_eval]
        query_vec = deterministic_text_embedding(req.styleQueryEn)

        # Precompute per-item SigLIP cosine similarity (normalized to [0.65, 0.96])
        item_sig_map: dict[str, float] = {}
        for e in kept_eval:
            raw_cos = float(np.dot(e.embedding, query_vec))
            item_sig_map[e.item.id] = float(np.clip(0.78 + raw_cos * 0.18, 0.60, 0.96))

        def build_candidates(day_temp: float, formal_bias: float) -> list[OutfitCandidateResult]:
            tops = [i for i in kept_items if i.cat == "top"]
            bots = [i for i in kept_items if i.cat in ("pants", "skirt")]
            dresses = [i for i in kept_items if i.cat == "dress"]
            shoes = [i for i in kept_items if i.cat == "shoes"]
            outers = [i for i in kept_items if i.cat == "outerwear"]

            shoe_opts: list[WardrobeItemInput | None] = list(shoes) if shoes else [None]
            if day_temp > 33.0 and not hc.presentationMode:
                outer_opts: list[WardrobeItemInput | None] = [None]
            elif day_temp <= 17.0 and outers:
                outer_opts = list(outers)
            else:
                outer_opts = [None, *outers]

            combos: list[list[WardrobeItemInput]] = []
            for t in tops:
                for b in bots:
                    for s in shoe_opts:
                        for o in outer_opts:
                            arr = [x for x in (t, b, s, o) if x is not None]
                            if pinned and not pinned.issubset({x.id for x in arr}):
                                continue
                            combos.append(arr)

            for d in dresses:
                for s in shoe_opts:
                    for o in outer_opts:
                        arr = [x for x in (d, s, o) if x is not None]
                        if pinned and not pinned.issubset({x.id for x in arr}):
                            continue
                        combos.append(arr)

            if not combos:
                return []

            # Batch CP score from trained ONNX/PyTorch if available
            batch_embs = [np.stack([emb_map[x.id] for x in arr], axis=0) for arr in combos]
            batch_cats = [[CATEGORY_TO_ID.get(x.cat, 7) for x in arr] for arr in combos]
            trained_cp_scores = self.scorer.score_compatibility_batch(batch_embs, batch_cats)

            results: list[OutfitCandidateResult] = []
            for idx, arr in enumerate(combos):
                cp = (
                    trained_cp_scores[idx]
                    if trained_cp_scores is not None
                    else self._heuristic_cp(arr)
                )
                sig = self._score_siglip_context(arr, item_sig_map, hc.presentationMode, day_temp, formal_bias)
                weather_sc = 0.40 if (day_temp <= 17.0 and not any(x.cat == "outerwear" for x in arr)) else 0.90
                mem_sc = self._score_memory_recency(arr, req.planningGoal.day2Rotation)

                penalty = 0.0
                if soft_relaxed:
                    for x in arr:
                        x_colors = {c.lower() for c in x.colors}
                        if any(c in banned for c in x_colors):
                            penalty += 0.18
                        if dc_colors and x.cat in ("top", "pants", "skirt", "dress"):
                            if not any(c in dc_colors for c in x_colors):
                                penalty += 0.10
                elif dc_colors:
                    for x in arr:
                        if x.cat == "shoes" and not any(c.lower() in dc_colors for c in x.colors):
                            penalty += 0.02

                total = float(
                    np.clip(
                        0.55 * cp + 0.25 * sig + 0.10 * weather_sc + 0.10 * mem_sc - penalty,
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
                            weather=round(weather_sc, 4),
                            memory=round(mem_sc, 4),
                            penalty=round(penalty, 4),
                            total=round(total, 4),
                        ),
                    )
                )

            results.sort(key=lambda r: r.scores.total, reverse=True)
            return results

        mode = req.planningGoal.mode
        dropped_audit = [
            DroppedItemAudit(id=e.item.id, name=e.item.name, reasons=e.reasons)
            for e in evaluated
            if not e.kept
        ]

        if mode == "single_top3":
            all_cands = build_candidates(temp_c, 1.0 if hc.presentationMode else 0.0)
            outfits = self._solve_single_top3(all_cands, req.planningGoal.excludedOutfits, kept_items)
            missing_cir = self._check_cir_missing(temp_c, kept_items, emb_map)
            return RecommendResponse(
                status="soft_relaxed" if soft_relaxed else "ok",
                softRelaxNote=soft_relax_note,
                conflictNotes=conflict_notes,
                mode=mode,
                outfits=outfits,
                missingItemsCIR=missing_cir,
                debugAudit=DebugAudit(
                    rawCount=len(raw_items),
                    keptCount=len(kept_items),
                    droppedCount=len(dropped_audit),
                    candidateCount=len(all_cands),
                    scoringBackend=self.scorer.backend_mode,
                    droppedItems=dropped_audit,
                ),
            )

        if mode == "weekly_no_repeat":
            days = req.context.days or [
                DayContextInput(dayLabel=f"Ngày {i + 1}", occasion="casual", tempC=temp_c, formalBias=0.0)
                for i in range(7)
            ]
            weekly, total_cands = self._solve_weekly(days, req, build_candidates, kept_items)
            return RecommendResponse(
                status="soft_relaxed" if soft_relaxed else "ok",
                softRelaxNote=soft_relax_note,
                conflictNotes=conflict_notes,
                mode=mode,
                weekly=weekly,
                debugAudit=DebugAudit(
                    rawCount=len(raw_items),
                    keptCount=len(kept_items),
                    droppedCount=len(dropped_audit),
                    candidateCount=total_cands,
                    scoringBackend=self.scorer.backend_mode,
                    droppedItems=dropped_audit,
                ),
            )

        # mode == "travel_capsule"
        days = req.context.days or [
            DayContextInput(dayLabel=f"Ngày {i + 1}", occasion="travel", tempC=temp_c, formalBias=0.0)
            for i in range(3)
        ]
        travel_plan, total_cands = self._solve_travel_capsule(days, req, build_candidates, kept_items)
        min_trip_temp = min(d.tempC for d in days)
        missing_cir = self._check_cir_missing(min_trip_temp, kept_items, emb_map)
        return RecommendResponse(
            status="soft_relaxed" if soft_relaxed else "ok",
            softRelaxNote=soft_relax_note,
            conflictNotes=conflict_notes,
            mode=mode,
            travel=travel_plan,
            missingItemsCIR=missing_cir,
            debugAudit=DebugAudit(
                rawCount=len(raw_items),
                keptCount=len(kept_items),
                droppedCount=len(dropped_audit),
                candidateCount=total_cands,
                scoringBackend=self.scorer.backend_mode,
                droppedItems=dropped_audit,
            ),
        )

    @staticmethod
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
            if outer.formality == "formal" and top and top.isHoodie:
                cp -= 0.18
            elif any(c.lower() in NEUTRAL_COLORS for c in outer.colors):
                cp += 0.04
        return float(np.clip(cp, 0.35, 0.98))

    @staticmethod
    def _score_siglip_context(
        items: list[WardrobeItemInput],
        item_sig_map: dict[str, float],
        presentation_mode: bool,
        day_temp: float,
        formal_bias: float,
    ) -> float:
        avg_item_sig = sum(item_sig_map.get(i.id, 0.78) for i in items) / max(1, len(items))
        sig = 0.50 * avg_item_sig + 0.40
        if presentation_mode:
            if any(i.formality == "formal" for i in items):
                sig += 0.08
            if any(i.formality == "smart_casual" for i in items):
                sig += 0.05
            else:
                sig -= 0.04
        if day_temp <= 17.0:
            has_outer = any(i.cat == "outerwear" for i in items)
            sig += 0.10 if has_outer else -0.22
            if any(i.weight in ("heavy", "medium") for i in items):
                sig += 0.04
        if day_temp > 33.0:
            sig += 0.08 if all(i.weight == "light" for i in items) else -0.06
        if formal_bias > 0.5 and any(i.formality in ("formal", "smart_casual") for i in items):
            sig += 0.05
        return float(np.clip(sig, 0.35, 0.98))

    @staticmethod
    def _score_memory_recency(items: list[WardrobeItemInput], day2_rotation: bool) -> float:
        avg_recency = sum(min(20, i.lastWornDays) for i in items) / max(1, len(items))
        avg_mem_pref = sum(i.styleMemoryScore for i in items) / max(1, len(items))
        mem = 0.72 + (avg_recency / 20.0) * 0.18 + avg_mem_pref * 0.08
        if day2_rotation:
            if any(i.lastWornDays <= 3 for i in items):
                mem -= 0.15
            else:
                mem += 0.10
        return float(np.clip(mem, 0.35, 0.98))

    @staticmethod
    def _solve_single_top3(
        all_cands: list[OutfitCandidateResult],
        excluded_outfits: list[list[str]],
        kept_items: list[WardrobeItemInput],
    ) -> list[OutfitCandidateResult]:
        excluded_keys = {"|".join(sorted(ids)) for ids in excluded_outfits}
        item_lookup = {i.id: i for i in kept_items}
        pool = [c for c in all_cands if "|".join(sorted(c.itemIds)) not in excluded_keys]

        picked: list[OutfitCandidateResult] = []
        while len(picked) < 3 and pool:
            best_idx = 0
            best_adj = -1e9
            for idx, c in enumerate(pool):
                c_items = [item_lookup[i] for i in c.itemIds if i in item_lookup]
                c_top = _main_top_id(c_items)
                c_bot = _main_bot_id(c_items)
                pen = 0.0
                for p in picked:
                    p_items = [item_lookup[i] for i in p.itemIds if i in item_lookup]
                    if c_top and c_top == _main_top_id(p_items):
                        pen += 0.08
                    if c_bot and c_bot == _main_bot_id(p_items):
                        pen += 0.06
                adj = c.scores.total - pen
                if adj > best_adj:
                    best_adj = adj
                    best_idx = idx
            picked.append(pool.pop(best_idx))
        return picked

    @staticmethod
    def _solve_weekly(
        days: list[DayContextInput],
        req: RecommendRequest,
        build_candidates,
        kept_items: list[WardrobeItemInput],
    ) -> tuple[list[WeeklyDayResult], int]:
        item_lookup = {i.id: i for i in kept_items}
        locked = req.planningGoal.lockedDays
        swap_idx = req.planningGoal.swapDayIndex

        used_tops: set[str] = set()
        for d_idx, locked_ids in locked.items():
            if swap_idx is not None and d_idx == swap_idx:
                continue
            for lid in locked_ids:
                it = item_lookup.get(lid)
                if it and it.cat in ("top", "dress"):
                    used_tops.add(lid)

        prev_bot_id: str | None = None
        weekly_out: list[WeeklyDayResult] = []
        max_cands = 0

        for idx, d in enumerate(days):
            if idx in locked and (swap_idx is None or idx != swap_idx):
                locked_ids = locked[idx]
                locked_names = [item_lookup[i].name if i in item_lookup else i for i in locked_ids]
                outfit = OutfitCandidateResult(
                    itemIds=locked_ids,
                    itemNames=locked_names,
                    scores=ScoreBreakdown(cp=0.90, siglip=0.88, weather=0.90, memory=0.85, total=0.89),
                )
                prev_bot_id = _main_bot_id([item_lookup[i] for i in locked_ids if i in item_lookup])
                weekly_out.append(
                    WeeklyDayResult(
                        dayIndex=idx,
                        dayLabel=d.dayLabel,
                        occasion=d.occasion,
                        tempC=d.tempC,
                        outfit=outfit,
                    )
                )
                continue

            cands = build_candidates(d.tempC, d.formalBias)
            max_cands = max(max_cands, len(cands))
            ranked: list[tuple[float, OutfitCandidateResult]] = []
            for c in cands:
                c_items = [item_lookup[i] for i in c.itemIds if i in item_lookup]
                t_id = _main_top_id(c_items)
                b_id = _main_bot_id(c_items)
                pen = 0.0
                if t_id and t_id in used_tops:
                    pen += 0.35
                if b_id and b_id == prev_bot_id:
                    pen += 0.25
                if swap_idx == idx and idx in locked and set(c.itemIds) == set(locked[idx]):
                    pen += 0.40
                ranked.append((c.scores.total - pen, c))

            ranked.sort(key=lambda x: x[0], reverse=True)
            chosen = ranked[0][1] if ranked else None
            if chosen:
                c_items = [item_lookup[i] for i in chosen.itemIds if i in item_lookup]
                t_id = _main_top_id(c_items)
                b_id = _main_bot_id(c_items)
                if t_id:
                    used_tops.add(t_id)
                prev_bot_id = b_id

            weekly_out.append(
                WeeklyDayResult(
                    dayIndex=idx,
                    dayLabel=d.dayLabel,
                    occasion=d.occasion,
                    tempC=d.tempC,
                    outfit=chosen,
                )
            )
        return weekly_out, max_cands

    @staticmethod
    def _solve_travel_capsule(
        days: list[DayContextInput],
        req: RecommendRequest,
        build_candidates,
        kept_items: list[WardrobeItemInput],
    ) -> tuple[TravelPlanResult, int]:
        item_lookup = {i.id: i for i in kept_items}
        pack_mode = req.planningGoal.packMode
        bots = [i for i in kept_items if i.cat in ("pants", "skirt")]
        shoes = [i for i in kept_items if i.cat == "shoes"]

        max_bots = 1 if pack_mode == "minimal" else (2 if pack_mode == "balanced" else 5)
        max_shoes = 1 if pack_mode == "minimal" else 2
        chosen_bots = {b.id for b in bots[:max_bots]}
        chosen_shoes = {s.id for s in shoes[:max_shoes]}
        used_tops: set[str] = set()

        plan_days: list[WeeklyDayResult] = []
        max_cands = 0
        for idx, d in enumerate(days):
            cands = build_candidates(d.tempC, d.formalBias)
            max_cands = max(max_cands, len(cands))
            ranked: list[tuple[float, OutfitCandidateResult]] = []
            for c in cands:
                c_items = [item_lookup[i] for i in c.itemIds if i in item_lookup]
                t_id = _main_top_id(c_items)
                b_id = _main_bot_id(c_items)
                adj = c.scores.total
                if t_id and t_id in used_tops:
                    adj -= 0.30
                if pack_mode != "variety" and b_id and b_id not in chosen_bots:
                    adj -= 0.15
                if pack_mode == "minimal" and chosen_shoes and not (set(c.itemIds) & chosen_shoes):
                    adj -= 0.10
                ranked.append((adj, c))
            ranked.sort(key=lambda x: x[0], reverse=True)
            chosen = ranked[0][1] if ranked else None
            if chosen:
                c_items = [item_lookup[i] for i in chosen.itemIds if i in item_lookup]
                t_id = _main_top_id(c_items)
                if t_id:
                    used_tops.add(t_id)
            plan_days.append(
                WeeklyDayResult(
                    dayIndex=idx,
                    dayLabel=d.dayLabel,
                    occasion=d.occasion,
                    tempC=d.tempC,
                    outfit=chosen,
                )
            )

        capsule_ids: list[str] = []
        seen: set[str] = set()
        total_slots = 0
        for pd in plan_days:
            if not pd.outfit:
                continue
            total_slots += len(pd.outfit.itemIds)
            for iid in pd.outfit.itemIds:
                if iid not in seen:
                    seen.add(iid)
                    capsule_ids.append(iid)
        capsule_names = [item_lookup[i].name if i in item_lookup else i for i in capsule_ids]

        return (
            TravelPlanResult(
                capsuleItemIds=capsule_ids,
                capsuleItemNames=capsule_names,
                totalWearSlots=total_slots,
                savedItemsCount=max(0, total_slots - len(capsule_ids)),
                days=plan_days,
            ),
            max_cands,
        )

    def _check_cir_missing(
        self,
        min_temp_c: float,
        kept_items: list[WardrobeItemInput],
        emb_map: dict[str, np.ndarray],
    ) -> list[MissingItemCIR]:
        missing: list[MissingItemCIR] = []
        has_outer = any(i.cat == "outerwear" for i in kept_items)
        if min_temp_c < 17.0 and not has_outer and kept_items:
            anchor = kept_items[:3]
            anchor_embs = np.stack([emb_map[i.id] for i in anchor], axis=0)
            anchor_cats = [CATEGORY_TO_ID.get(i.cat, 7) for i in anchor]
            cir_vec = self.scorer.query_complementary(
                anchor_embs, anchor_cats, CATEGORY_TO_ID["outerwear"]
            )
            if cir_vec is None:
                cir_vec = deterministic_text_embedding("warm trench coat wool outerwear cold weather")
            b64, scale = quantize_embedding_int8(cir_vec)
            missing.append(
                MissingItemCIR(
                    targetCategory="outerwear",
                    reason=f"Nhiệt độ {min_temp_c:.0f}°C (<17°C) nhưng tủ hiện thiếu áo khoác ấm.",
                    suggestedQueryEn="warm trench coat or wool outerwear for cold weather",
                    queryEmbeddingInt8Base64=b64,
                    queryScale=scale,
                )
            )
        return missing
