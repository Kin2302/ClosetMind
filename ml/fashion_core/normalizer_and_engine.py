"""Stateless recommendation orchestrator and 4a/4b/4c+CIR solvers."""

from __future__ import annotations

import numpy as np

from .embedder import SigLipEmbedderAdapter
from .model import (
    CATEGORY_TO_ID,
    OutfitScorerAdapter,
    dequantize_embedding_int8,
    quantize_embedding_int8,
)
from .rules_and_scoring import (
    build_day_candidates,
    filter_wardrobe_for_day,
    main_bot_id,
    main_top_id,
    outfit_key,
)
from .schemas import (
    DayPlanInput,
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


def _merge_notices(*notices: str | None) -> str | None:
    parts = [n.strip() for n in notices if n and n.strip()]
    return " ".join(parts) if parts else None


class FashionRecommendationEngine:
    """Stateless recommendation engine combining generalized rules with FashionSigLIP + OutfitTransformer."""

    def __init__(
        self,
        scorer: OutfitScorerAdapter | None = None,
        embedder: SigLipEmbedderAdapter | None = None,
    ) -> None:
        self.scorer = scorer or OutfitScorerAdapter()
        self.embedder = embedder or SigLipEmbedderAdapter()

    def _resolve_item_embedding(self, item: WardrobeItemInput) -> np.ndarray:
        if item.embeddingInt8Base64 and item.scale:
            return dequantize_embedding_int8(item.embeddingInt8Base64, item.scale)
        label = item.enLabel or f"{item.name} {item.cat} {' '.join(item.colors)} {item.formality} {item.weight if hasattr(item, 'weight') else item.weatherWeight}"
        return self.embedder.embed_text(label)

    def recommend(self, req: RecommendRequest) -> RecommendResponse:
        emb_map = {it.id: self._resolve_item_embedding(it) for it in req.wardrobe}
        item_lookup = {it.id: it for it in req.wardrobe}
        has_shoes = any(it.cat == "shoes" for it in req.wardrobe)
        no_shoes_notice = None if has_shoes else "Tủ hiện chưa có giày nên tạm phối không kèm giày."

        mode = req.planningGoal.mode
        if mode == "single_top3":
            return self._run_single_top3(req, emb_map, item_lookup, no_shoes_notice)
        if mode == "weekly_no_repeat":
            return self._run_weekly(req, emb_map, item_lookup, no_shoes_notice)
        return self._run_travel(req, emb_map, item_lookup, no_shoes_notice)

    def _run_single_top3(
        self,
        req: RecommendRequest,
        emb_map: dict[str, np.ndarray],
        item_lookup: dict[str, WardrobeItemInput],
        no_shoes_notice: str | None,
    ) -> RecommendResponse:
        day = req.days[0]
        f_res = filter_wardrobe_for_day(req.wardrobe, day)
        query_vec = self.embedder.embed_text(day.styleQueryEn)
        all_cands = build_day_candidates(
            day, f_res, emb_map, query_vec, self.scorer, req.planningGoal.day2Rotation
        )

        if not all_cands:
            return RecommendResponse(
                status="insufficient_wardrobe",
                notice="Tủ đồ hiện chưa đủ món phù hợp để ghép bộ.",
                softRelaxNote=f_res.soft_relax_note,
                conflictNotes=f_res.conflict_notes,
                mode="single_top3",
                outfits=[],
                debugAudit=DebugAudit(
                    rawCount=len(req.wardrobe),
                    keptCount=len(f_res.kept_items),
                    droppedCount=len(f_res.dropped_audit),
                    candidateCount=0,
                    scoringBackend=self.scorer.backend_mode,
                    embedBackend=self.embedder.backend_mode,
                    droppedItems=f_res.dropped_audit,
                ),
            )

        outfits = self._solve_single_top3(all_cands, req.planningGoal.excludedOutfits, item_lookup)
        if not outfits:
            return RecommendResponse(
                status="exhausted",
                notice="Bạn đã xem hết các cách phối phù hợp hiện có. Hãy xem lại từ đầu hoặc nới bớt điều kiện lọc.",
                softRelaxNote=f_res.soft_relax_note,
                conflictNotes=f_res.conflict_notes,
                mode="single_top3",
                outfits=[],
                debugAudit=DebugAudit(
                    rawCount=len(req.wardrobe),
                    keptCount=len(f_res.kept_items),
                    droppedCount=len(f_res.dropped_audit),
                    candidateCount=len(all_cands),
                    scoringBackend=self.scorer.backend_mode,
                    embedBackend=self.embedder.backend_mode,
                    droppedItems=f_res.dropped_audit,
                ),
            )

        missing_cir = self._check_cir_missing(day.weather.tempMinC, f_res.kept_items, emb_map)
        return RecommendResponse(
            status="soft_relaxed" if f_res.soft_relaxed else "ok",
            notice=no_shoes_notice,
            softRelaxNote=f_res.soft_relax_note,
            conflictNotes=f_res.conflict_notes,
            mode="single_top3",
            outfits=outfits,
            missingItemsCIR=missing_cir,
            debugAudit=DebugAudit(
                rawCount=len(req.wardrobe),
                keptCount=len(f_res.kept_items),
                droppedCount=len(f_res.dropped_audit),
                candidateCount=len(all_cands),
                scoringBackend=self.scorer.backend_mode,
                embedBackend=self.embedder.backend_mode,
                droppedItems=f_res.dropped_audit,
            ),
        )

    @staticmethod
    def _solve_single_top3(
        all_cands: list[OutfitCandidateResult],
        excluded_outfits: list[list[str]],
        item_lookup: dict[str, WardrobeItemInput],
    ) -> list[OutfitCandidateResult]:
        excluded_keys = {outfit_key(ids) for ids in excluded_outfits}
        pool = [c for c in all_cands if outfit_key(c.itemIds) not in excluded_keys]

        picked: list[OutfitCandidateResult] = []
        while len(picked) < 3 and pool:
            best_idx = 0
            best_adj = -1e9
            for idx, c in enumerate(pool):
                c_items = [item_lookup[i] for i in c.itemIds if i in item_lookup]
                c_top = main_top_id(c_items)
                c_bot = main_bot_id(c_items)
                pen = 0.0
                for p in picked:
                    p_items = [item_lookup[i] for i in p.itemIds if i in item_lookup]
                    if c_top and c_top == main_top_id(p_items):
                        pen += 0.08
                    if c_bot and c_bot == main_bot_id(p_items):
                        pen += 0.06
                adj = c.scores.total - pen
                if adj > best_adj:
                    best_adj = adj
                    best_idx = idx
            picked.append(pool.pop(best_idx))
        return picked

    def _run_weekly(
        self,
        req: RecommendRequest,
        emb_map: dict[str, np.ndarray],
        item_lookup: dict[str, WardrobeItemInput],
        no_shoes_notice: str | None,
    ) -> RecommendResponse:
        locked = req.planningGoal.lockedDays
        swap_idx = req.planningGoal.swapDayIndex
        excluded_keys = {outfit_key(ids) for ids in req.planningGoal.excludedOutfits}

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
        conflict_notes: list[str] = []
        soft_notes: list[str] = []
        any_soft_relaxed = False
        swap_exhausted = False
        max_cands = 0
        last_dropped: list[DroppedItemAudit] = []
        last_kept_count = len(req.wardrobe)

        for idx, d in enumerate(req.days):
            if idx in locked and (swap_idx is None or idx != swap_idx):
                locked_ids = locked[idx]
                locked_names = [item_lookup[i].name if i in item_lookup else i for i in locked_ids]
                outfit = OutfitCandidateResult(
                    itemIds=locked_ids,
                    itemNames=locked_names,
                    scores=ScoreBreakdown(cp=0.90, siglip=0.88, weather=0.90, memory=0.85, total=0.89),
                )
                prev_bot_id = main_bot_id([item_lookup[i] for i in locked_ids if i in item_lookup])
                weekly_out.append(
                    WeeklyDayResult(dayIndex=idx, dayLabel=d.dayLabel, occasion=d.occasion, weather=d.weather, outfit=outfit)
                )
                continue

            f_res = filter_wardrobe_for_day(req.wardrobe, d)
            last_dropped = f_res.dropped_audit
            last_kept_count = len(f_res.kept_items)
            for note in f_res.conflict_notes:
                if note not in conflict_notes:
                    conflict_notes.append(note)
            if f_res.soft_relaxed:
                any_soft_relaxed = True
                if f_res.soft_relax_note and f_res.soft_relax_note not in soft_notes:
                    soft_notes.append(f_res.soft_relax_note)

            query_vec = self.embedder.embed_text(d.styleQueryEn)
            cands = build_day_candidates(d, f_res, emb_map, query_vec, self.scorer, req.planningGoal.day2Rotation)
            max_cands = max(max_cands, len(cands))

            if swap_idx == idx:
                day_excluded = set(excluded_keys)
                if idx in locked:
                    day_excluded.add(outfit_key(locked[idx]))
                cands = [c for c in cands if outfit_key(c.itemIds) not in day_excluded]
                if not cands:
                    swap_exhausted = True

            ranked: list[tuple[float, OutfitCandidateResult]] = []
            for c in cands:
                c_items = [item_lookup[i] for i in c.itemIds if i in item_lookup]
                t_id = main_top_id(c_items)
                b_id = main_bot_id(c_items)
                pen = 0.0
                if t_id and t_id in used_tops:
                    pen += 0.35
                if b_id and b_id == prev_bot_id:
                    pen += 0.25
                ranked.append((c.scores.total - pen, c))

            ranked.sort(key=lambda x: x[0], reverse=True)
            chosen = ranked[0][1] if ranked else None
            if chosen:
                c_items = [item_lookup[i] for i in chosen.itemIds if i in item_lookup]
                t_id = main_top_id(c_items)
                b_id = main_bot_id(c_items)
                if t_id:
                    used_tops.add(t_id)
                prev_bot_id = b_id

            weekly_out.append(
                WeeklyDayResult(dayIndex=idx, dayLabel=d.dayLabel, occasion=d.occasion, weather=d.weather, outfit=chosen)
            )

        status: str = "exhausted" if swap_exhausted else ("soft_relaxed" if any_soft_relaxed else "ok")
        notice = (
            "Đã hết lựa chọn mới cho ngày này. Bạn có thể xem lại từ đầu hoặc đổi món ghim."
            if swap_exhausted
            else no_shoes_notice
        )
        return RecommendResponse(
            status=status,  # type: ignore[arg-type]
            notice=notice,
            softRelaxNote=soft_notes[0] if soft_notes else None,
            conflictNotes=conflict_notes,
            mode="weekly_no_repeat",
            weekly=weekly_out,
            debugAudit=DebugAudit(
                rawCount=len(req.wardrobe),
                keptCount=last_kept_count,
                droppedCount=len(last_dropped),
                candidateCount=max_cands,
                scoringBackend=self.scorer.backend_mode,
                embedBackend=self.embedder.backend_mode,
                droppedItems=last_dropped,
            ),
        )

    @staticmethod
    def _select_versatile_axis(
        day_cands_list: list[list[OutfitCandidateResult]],
        item_lookup: dict[str, WardrobeItemInput],
        preferred_packed: set[str],
        pack_mode: str,
    ) -> tuple[set[str], set[str]]:
        """Rank bottoms & shoes by cross-day appearance + compatibility score instead of taking [:N]."""
        num_days = max(1, len(day_cands_list))
        bot_scores: dict[str, list[float]] = {}
        bot_days: dict[str, set[int]] = {}
        shoe_scores: dict[str, list[float]] = {}
        shoe_days: dict[str, set[int]] = {}

        for day_idx, cands in enumerate(day_cands_list):
            for c in cands[:30]:
                for iid in c.itemIds:
                    it = item_lookup.get(iid)
                    if not it:
                        continue
                    if it.cat in ("pants", "skirt"):
                        bot_scores.setdefault(iid, []).append(c.scores.total)
                        bot_days.setdefault(iid, set()).add(day_idx)
                    elif it.cat == "shoes":
                        shoe_scores.setdefault(iid, []).append(c.scores.total)
                        shoe_days.setdefault(iid, set()).add(day_idx)

        def rank_axis(scores_map: dict[str, list[float]], days_map: dict[str, set[int]]) -> list[str]:
            scored: list[tuple[float, str]] = []
            for iid, sc_list in scores_map.items():
                coverage = len(days_map[iid]) / num_days
                avg_total = sum(sc_list) / len(sc_list)
                pref_bonus = 0.25 if iid in preferred_packed else 0.0
                scored.append((0.40 * coverage + 0.60 * avg_total + pref_bonus, iid))
            scored.sort(key=lambda x: x[0], reverse=True)
            return [iid for _, iid in scored]

        max_bots = 1 if pack_mode == "minimal" else (2 if pack_mode == "balanced" else 5)
        max_shoes = 1 if pack_mode == "minimal" else 2
        chosen_bots = set(rank_axis(bot_scores, bot_days)[:max_bots])
        chosen_shoes = set(rank_axis(shoe_scores, shoe_days)[:max_shoes])
        return chosen_bots, chosen_shoes

    def _run_travel(
        self,
        req: RecommendRequest,
        emb_map: dict[str, np.ndarray],
        item_lookup: dict[str, WardrobeItemInput],
        no_shoes_notice: str | None,
    ) -> RecommendResponse:
        preferred_packed = set(req.planningGoal.preferredPackedItemIds)
        locked = req.planningGoal.lockedDays
        swap_idx = req.planningGoal.swapDayIndex
        excluded_keys = {outfit_key(ids) for ids in req.planningGoal.excludedOutfits}
        pack_mode = req.planningGoal.packMode

        day_cands_list: list[list[OutfitCandidateResult]] = []
        conflict_notes: list[str] = []
        soft_notes: list[str] = []
        any_soft_relaxed = False
        max_cands = 0
        last_dropped: list[DroppedItemAudit] = []
        kept_union: dict[str, WardrobeItemInput] = {}

        for d in req.days:
            f_res = filter_wardrobe_for_day(req.wardrobe, d)
            last_dropped = f_res.dropped_audit
            for it in f_res.kept_items:
                kept_union[it.id] = it
            for note in f_res.conflict_notes:
                if note not in conflict_notes:
                    conflict_notes.append(note)
            if f_res.soft_relaxed:
                any_soft_relaxed = True
                if f_res.soft_relax_note and f_res.soft_relax_note not in soft_notes:
                    soft_notes.append(f_res.soft_relax_note)
            query_vec = self.embedder.embed_text(d.styleQueryEn)
            cands = build_day_candidates(
                d, f_res, emb_map, query_vec, self.scorer, req.planningGoal.day2Rotation, protected_ids=preferred_packed
            )
            max_cands = max(max_cands, len(cands))
            day_cands_list.append(cands)

        chosen_bots, chosen_shoes = self._select_versatile_axis(
            day_cands_list, item_lookup, preferred_packed, pack_mode
        )
        already_packed: set[str] = set(preferred_packed)
        used_tops: set[str] = set()
        for d_idx, l_ids in locked.items():
            if swap_idx is not None and d_idx == swap_idx:
                continue
            already_packed.update(l_ids)
            for lid in l_ids:
                it = item_lookup.get(lid)
                if it and it.cat in ("top", "dress"):
                    used_tops.add(lid)

        plan_days: list[WeeklyDayResult] = []
        swap_exhausted = False
        for idx, d in enumerate(req.days):
            if idx in locked and (swap_idx is None or idx != swap_idx):
                locked_ids = locked[idx]
                locked_names = [item_lookup[i].name if i in item_lookup else i for i in locked_ids]
                outfit = OutfitCandidateResult(
                    itemIds=locked_ids,
                    itemNames=locked_names,
                    scores=ScoreBreakdown(cp=0.90, siglip=0.88, weather=0.90, memory=0.85, total=0.89),
                )
                plan_days.append(
                    WeeklyDayResult(dayIndex=idx, dayLabel=d.dayLabel, occasion=d.occasion, weather=d.weather, outfit=outfit)
                )
                continue

            cands = day_cands_list[idx]
            if swap_idx == idx:
                day_excluded = set(excluded_keys)
                if idx in locked:
                    day_excluded.add(outfit_key(locked[idx]))
                cands = [c for c in cands if outfit_key(c.itemIds) not in day_excluded]
                if not cands:
                    swap_exhausted = True

            ranked: list[tuple[float, OutfitCandidateResult]] = []
            for c in cands:
                c_items = [item_lookup[i] for i in c.itemIds if i in item_lookup]
                t_id = main_top_id(c_items)
                b_id = main_bot_id(c_items)
                adj = c.scores.total
                if t_id and t_id in used_tops:
                    adj -= 0.30
                if pack_mode != "variety" and b_id and chosen_bots and b_id not in chosen_bots:
                    adj -= 0.15
                if pack_mode == "minimal" and chosen_shoes and not (set(c.itemIds) & chosen_shoes):
                    adj -= 0.10
                if preferred_packed and (set(c.itemIds) & preferred_packed):
                    adj += 0.08
                if swap_idx is not None and already_packed:
                    reused = len(set(c.itemIds) & already_packed)
                    adj += 0.03 * reused
                ranked.append((adj, c))

            ranked.sort(key=lambda x: x[0], reverse=True)
            chosen = ranked[0][1] if ranked else None
            if chosen:
                c_items = [item_lookup[i] for i in chosen.itemIds if i in item_lookup]
                t_id = main_top_id(c_items)
                if t_id:
                    used_tops.add(t_id)
            plan_days.append(
                WeeklyDayResult(dayIndex=idx, dayLabel=d.dayLabel, occasion=d.occasion, weather=d.weather, outfit=chosen)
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

        min_trip_temp = min(d.weather.tempMinC for d in req.days)
        missing_cir = self._check_cir_missing(min_trip_temp, list(kept_union.values()), emb_map)
        status: str = "exhausted" if swap_exhausted else ("soft_relaxed" if any_soft_relaxed else "ok")
        notice = (
            "Đã hết lựa chọn mới cho ngày này. Bạn có thể xem lại từ đầu hoặc đổi món ghim."
            if swap_exhausted
            else no_shoes_notice
        )

        return RecommendResponse(
            status=status,  # type: ignore[arg-type]
            notice=_merge_notices(notice),
            softRelaxNote=soft_notes[0] if soft_notes else None,
            conflictNotes=conflict_notes,
            mode="travel_capsule",
            travel=TravelPlanResult(
                capsuleItemIds=capsule_ids,
                capsuleItemNames=capsule_names,
                totalWearSlots=total_slots,
                savedItemsCount=max(0, total_slots - len(capsule_ids)),
                days=plan_days,
            ),
            missingItemsCIR=missing_cir,
            debugAudit=DebugAudit(
                rawCount=len(req.wardrobe),
                keptCount=len(kept_union),
                droppedCount=len(last_dropped),
                candidateCount=max_cands,
                scoringBackend=self.scorer.backend_mode,
                embedBackend=self.embedder.backend_mode,
                droppedItems=last_dropped,
            ),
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
                cir_vec = self.embedder.embed_text("warm trench coat wool outerwear cold weather")
            b64, scale = quantize_embedding_int8(cir_vec)
            missing.append(
                MissingItemCIR(
                    targetCategory="outerwear",
                    reason=f"Nhiệt độ xuống {min_temp_c:.0f}°C (<17°C) nhưng tủ hiện thiếu áo khoác ấm.",
                    suggestedQueryEn="warm trench coat or wool outerwear for cold weather",
                    queryEmbeddingInt8Base64=b64,
                    queryScale=scale,
                )
            )
        return missing
