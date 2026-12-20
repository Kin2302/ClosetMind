"""Declarative fashion codebook loader, keyword synonym matcher, occasion filter, and rule scorer."""

from __future__ import annotations

import functools
import json
import unicodedata
from pathlib import Path
from typing import Any

import numpy as np

from .schemas import DayPlanInput, WardrobeItemInput

_CODEBOOK_PATH = Path(__file__).with_name("fashion_codebook.json")


@functools.lru_cache(maxsize=1)
def load_codebook() -> dict[str, Any]:
    with _CODEBOOK_PATH.open("r", encoding="utf-8") as f:
        return json.load(f)


def get_weights() -> dict[str, float]:
    return load_codebook()["weights"]


def normalize_vn(text: str) -> str:
    decomposed = unicodedata.normalize("NFD", text.strip().lower())
    stripped = "".join(ch for ch in decomposed if unicodedata.category(ch) != "Mn")
    stripped = stripped.replace("đ", "d")
    return " ".join(stripped.split())


@functools.lru_cache(maxsize=1)
def _synonym_lookup() -> dict[str, list[str]]:
    groups: list[list[str]] = load_codebook().get("keywordSynonyms", [])
    mapping: dict[str, list[str]] = {}
    for group in groups:
        norm_group = [normalize_vn(term) for term in group if term.strip()]
        for term in norm_group:
            existing = mapping.setdefault(term, [])
            for candidate in norm_group:
                if candidate not in existing:
                    existing.append(candidate)
    return mapping


def _expand_keyword_terms(keyword: str) -> list[str]:
    norm = normalize_vn(keyword)
    if not norm:
        return []
    terms = [norm]
    lookup = _synonym_lookup()
    if norm in lookup:
        for syn in lookup[norm]:
            if syn not in terms:
                terms.append(syn)
    else:
        for key, syns in lookup.items():
            if len(key) >= 3 and key in norm:
                for syn in syns:
                    if syn not in terms:
                        terms.append(syn)
    return terms


def item_matches_keyword(item: WardrobeItemInput, keyword: str) -> bool:
    terms = _expand_keyword_terms(keyword)
    if not terms:
        return False

    haystack_parts = [
        item.name,
        item.enLabel or "",
        item.cat,
        " ".join(item.colors),
        item.pattern or "",
        item.fit or "",
        " ".join(item.lifeTags),
    ]
    haystack = normalize_vn(" ".join(haystack_parts))
    return any(term in haystack for term in terms)


def occasion_allows_item(item: WardrobeItemInput, occasion: str) -> tuple[bool, str | None]:
    """Progressive occasion check (Tier 2): checks explicit item.occasions and codebook softExcludeLifeTags."""
    if item.occasions and occasion not in item.occasions:
        return False, f"Không thuộc dịp mặc ({occasion})"

    occ_cfg = load_codebook().get("occasions", {}).get(occasion)
    if occ_cfg and item.lifeTags:
        soft_excludes = set(occ_cfg.get("softExcludeLifeTags", []))
        hit = next((tag for tag in item.lifeTags if tag in soft_excludes), None)
        if hit is not None:
            return False, f"Không hợp bối cảnh {occasion} ({hit})"

    return True, None


def build_default_slot_queries(
    occasion: str,
    style_preset: str | None,
    fallback_query: str,
) -> dict[str, str]:
    occ_cfg = load_codebook().get("occasions", {}).get(occasion, {})
    defaults: dict[str, str] = dict(occ_cfg.get("defaultSlotQueriesEn", {}))
    preset = (style_preset or "auto").strip().lower()
    preset_prefix = "" if preset in ("", "auto") else f"{preset.replace('_', ' ')} "
    result: dict[str, str] = {}
    for slot in ("top", "bottom", "dress", "shoes", "outerwear"):
        base = defaults.get(slot) or fallback_query
        result[slot] = f"{preset_prefix}{base}".strip()
    return result


def score_codebook_rules(items: list[WardrobeItemInput], day: DayPlanInput) -> float:
    """Pillar 3 (20%): Occasion match, stylePreset alignment, color/pattern harmony, formality & proportion."""
    cb = load_codebook()
    occ_cfg = cb.get("occasions", {}).get(day.occasion, {})
    preset_cfg = cb.get("stylePresets", {}).get((day.stylePreset or "auto").lower(), {})
    aesthetic = cb.get("aestheticRules", {})

    score = 0.78

    # 1. Occasion alignment (tags, formality, lifeTags)
    pref_formality = set(occ_cfg.get("preferredFormality", []))
    pref_tags = set(occ_cfg.get("preferLifeTags", []))
    avoid_tags = set(occ_cfg.get("avoidLifeTags", []))

    for it in items:
        if it.occasions:
            score += 0.04 if day.occasion in it.occasions else -0.10
        if pref_formality:
            score += 0.03 if it.formality in pref_formality else -0.05
        if it.lifeTags:
            if any(t in pref_tags for t in it.lifeTags):
                score += 0.03
            if any(t in avoid_tags for t in it.lifeTags):
                score -= 0.08

    # 2. Style preset alignment
    p_formality = set(preset_cfg.get("preferFormality", []))
    p_tags = set(preset_cfg.get("preferLifeTags", []))
    p_patterns = set(preset_cfg.get("preferPatterns", []))
    if p_formality or p_tags or p_patterns:
        for it in items:
            if p_formality and it.formality in p_formality:
                score += 0.02
            if p_tags and any(t in p_tags for t in it.lifeTags):
                score += 0.02
            if p_patterns and it.pattern and it.pattern in p_patterns:
                score += 0.015

    # 3. Color harmony (neutral balance + max accent colors)
    neutrals = set(aesthetic.get("neutralColors", ["black", "white", "gray", "beige", "brown"]))
    accent_colors: set[str] = set()
    has_neutral = False
    for it in items:
        for c in it.colors:
            cl = c.lower()
            if cl in neutrals:
                has_neutral = True
            else:
                accent_colors.add(cl)
    if has_neutral:
        score += 0.04
    max_accents = int(aesthetic.get("maxAccentColors", 2))
    if len(accent_colors) > max_accents:
        score -= 0.08 * (len(accent_colors) - max_accents)

    # 4. Pattern harmony (avoid 2+ non-solid core pieces clashing)
    core_items = [i for i in items if i.cat in ("top", "pants", "skirt", "dress", "outerwear")]
    patterned_count = sum(1 for i in core_items if i.pattern is not None and i.pattern != "solid")
    if patterned_count >= 2:
        score -= float(aesthetic.get("patternClashPenalty", 0.14))

    # 5. Formality coherence across outfit
    has_formal = any(i.formality == "formal" for i in items)
    has_ultra_casual_tag = any(
        any(t in ("active_sportswear", "open_toe_beach", "lounge_street_hoodie") for t in i.lifeTags)
        for i in items
    )
    if has_formal and has_ultra_casual_tag:
        score -= float(aesthetic.get("formalityGapPenalty", 0.18))

    # 6. Silhouette proportion contrast
    top = next((i for i in items if i.cat == "top"), None)
    bot = next((i for i in items if i.cat in ("pants", "skirt")), None)
    if top and bot and top.fit and bot.fit:
        fits = {top.fit, bot.fit}
        if ("slim" in fits and ("relaxed" in fits or "oversized" in fits)) or (
            "regular" in fits and "relaxed" in fits
        ):
            score += float(aesthetic.get("proportionBonus", 0.05))

    return float(np.clip(score, 0.30, 0.99))
