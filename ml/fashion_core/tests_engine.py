"""Comprehensive unit, ONNX parity, and FastAPI endpoint tests for ClosetMind Fashion AI Core."""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import onnxruntime as ort
import pytest
import torch
from fastapi.testclient import TestClient

from ml.fashion_core.model import (
    CATEGORY_TO_ID,
    EMBED_DIM,
    OutfitTransformer,
    dequantize_embedding_int8,
    export_outfit_transformer_onnx,
    fuse_image_text_embedding,
    quantize_embedding_int8,
)
from ml.fashion_core.normalizer_and_engine import FashionRecommendationEngine
from ml.fashion_core.schemas import (
    ContextInput,
    DayContextInput,
    HardConstraintsInput,
    PlanningGoalInput,
    RecommendRequest,
    WardrobeItemInput,
)
from ml.fashion_core.server import app

CASES_PATH = Path(__file__).resolve().parents[1] / "benchmark" / "cases_closetmind.json"


def _sample_wardrobe() -> list[WardrobeItemInput]:
    if CASES_PATH.exists():
        data = json.loads(CASES_PATH.read_text(encoding="utf-8"))
        return [WardrobeItemInput(**it) for it in data["items"] if "women" in it.get("packs", [])]
    return [
        WardrobeItemInput(id="t1", name="Áo thun trắng", cat="top", colors=["white"], formality="casual", weight="light", lastWornDays=2),
        WardrobeItemInput(id="t2", name="Áo sơ mi be", cat="top", colors=["beige"], formality="smart_casual", weight="light", lastWornDays=5),
        WardrobeItemInput(id="t3", name="Áo polo navy", cat="top", colors=["blue"], formality="smart_casual", weight="medium", lastWornDays=9),
        WardrobeItemInput(id="t4", name="Blouse hồng", cat="top", colors=["pink"], formality="smart_casual", weight="light", lastWornDays=8),
        WardrobeItemInput(id="t5", name="Áo cổ lọ đen", cat="top", colors=["black"], formality="formal", weight="heavy", lastWornDays=20),
        WardrobeItemInput(id="t6", name="Hoodie xám", cat="top", colors=["gray"], formality="casual", weight="heavy", isHoodie=True, lastWornDays=6),
        WardrobeItemInput(id="t7", name="Sơ mi Oxford trắng", cat="top", colors=["white"], formality="smart_casual", weight="light", lastWornDays=12),
        WardrobeItemInput(id="b1", name="Quần kaki be", cat="pants", colors=["beige"], formality="smart_casual", weight="light", lastWornDays=3),
        WardrobeItemInput(id="b2", name="Quần tây đen", cat="pants", colors=["black"], formality="formal", weight="medium", lastWornDays=7),
        WardrobeItemInput(id="b3", name="Chân váy midi nâu", cat="skirt", colors=["brown"], formality="smart_casual", weight="light", lastWornDays=14),
        WardrobeItemInput(id="b4", name="Chân váy ngắn đen", cat="skirt", colors=["black"], formality="casual", weight="light", isShort=True, lastWornDays=11),
        WardrobeItemInput(id="o1", name="Trench coat be", cat="outerwear", colors=["beige"], formality="smart_casual", weight="heavy", lastWornDays=25),
        WardrobeItemInput(id="s1", name="Sneaker trắng", cat="shoes", colors=["white"], formality="casual", weight="light", lastWornDays=1),
    ]


def test_int8_quantization_roundtrip_and_size() -> None:
    rng = np.random.default_rng(42)
    vec = rng.standard_normal(EMBED_DIM).astype(np.float32)
    vec = vec / np.linalg.norm(vec)

    b64, scale = quantize_embedding_int8(vec)
    assert len(b64) == 1024  # 768 bytes base64-encoded = 1024 chars (~1.00 KB)

    restored = dequantize_embedding_int8(b64, scale)
    cos = float(np.dot(vec, restored))
    assert cos > 0.998


def test_75_25_fusion_is_unit_norm() -> None:
    img = np.ones(EMBED_DIM, dtype=np.float32)
    txt = np.arange(EMBED_DIM, dtype=np.float32)
    fused = fuse_image_text_embedding(img, txt, image_weight=0.75)
    assert fused.shape == (EMBED_DIM,)
    assert abs(float(np.linalg.norm(fused)) - 1.0) < 1e-5


def test_outfit_transformer_forward_and_onnx_parity(tmp_path: Path) -> None:
    torch.manual_seed(42)
    model = OutfitTransformer().eval()
    cp_path, cir_path = export_outfit_transformer_onnx(model, tmp_path)
    assert cp_path.exists() and cir_path.exists()

    embs = torch.randn(2, 4, EMBED_DIM, dtype=torch.float32)
    cats = torch.tensor([[0, 1, 5, 4], [3, 5, 0, 0]], dtype=torch.long)
    mask = torch.tensor([[False, False, False, False], [False, False, True, True]], dtype=torch.bool)
    target = torch.tensor([4, 4], dtype=torch.long)

    with torch.no_grad():
        pt_cp = model.forward_cp(embs, cats, mask).numpy()
        pt_cir = model.forward_cir(embs, cats, target, mask).numpy()

    cp_sess = ort.InferenceSession(str(cp_path), providers=["CPUExecutionProvider"])
    ort_cp = cp_sess.run(
        ["cp_logits"],
        {"item_embs": embs.numpy(), "item_cats": cats.numpy(), "padding_mask": mask.numpy()},
    )[0]
    assert np.allclose(pt_cp, ort_cp, atol=1e-4)

    cir_sess = ort.InferenceSession(str(cir_path), providers=["CPUExecutionProvider"])
    ort_cir = cir_sess.run(
        ["cir_query"],
        {
            "item_embs": embs.numpy(),
            "item_cats": cats.numpy(),
            "target_cat": target.numpy(),
            "padding_mask": mask.numpy(),
        },
    )[0]
    assert np.allclose(pt_cir, ort_cir, atol=1e-4)


def test_conflict_resolution_and_soft_relax() -> None:
    engine = FashionRecommendationEngine()
    items = _sample_wardrobe()

    # Conflict: banned black vs Dress code B (black + white) -> black removed, white kept
    req_conflict = RecommendRequest(
        hardConstraints=HardConstraintsInput(
            bannedColors=["black"],
            dressCodeColors=["black", "white"],
            dressCodeName="B: Đen–Trắng",
            presentationMode=True,
        ),
        styleQueryEn="crisp white presentation smart casual",
        context=ContextInput(tempC=27.0),
        planningGoal=PlanningGoalInput(mode="single_top3"),
        wardrobe=items,
    )
    res = engine.recommend(req_conflict)
    assert len(res.conflictNotes) == 1
    assert len(res.outfits) >= 1
    item_lookup = {i.id: i for i in items}
    for o in res.outfits:
        for iid in o.itemIds:
            assert not item_lookup[iid].isHoodie
            assert not item_lookup[iid].isShort

    # Strict status="ok" when banning black + Dress code A (white + beige)
    req_strict_ok = RecommendRequest(
        hardConstraints=HardConstraintsInput(
            bannedColors=["black"],
            dressCodeColors=["white", "beige"],
            dressCodeName="A: Trắng–Be",
            presentationMode=True,
        ),
        styleQueryEn="white and beige presentation",
        context=ContextInput(tempC=27.0),
        planningGoal=PlanningGoalInput(mode="single_top3"),
        wardrobe=items,
    )
    res_ok = engine.recommend(req_strict_ok)
    assert res_ok.status == "ok"
    for o in res_ok.outfits:
        for iid in o.itemIds:
            assert "black" not in item_lookup[iid].colors

    # Soft relax when banning all colors
    req_empty = RecommendRequest(
        hardConstraints=HardConstraintsInput(
            bannedColors=["white", "beige", "black", "blue", "brown", "green", "pink", "gray"],
            modestRequired=True,
        ),
        context=ContextInput(tempC=34.0),
        planningGoal=PlanningGoalInput(mode="single_top3"),
        wardrobe=items,
    )
    res_rel = engine.recommend(req_empty)
    assert res_rel.status == "soft_relaxed"
    assert res_rel.softRelaxNote is not None
    assert len(res_rel.outfits) >= 1
    for o in res_rel.outfits:
        for iid in o.itemIds:
            assert not item_lookup[iid].isShort
            assert item_lookup[iid].weight != "heavy"


def test_weekly_no_repeat_and_swap_day() -> None:
    engine = FashionRecommendationEngine()
    items = _sample_wardrobe()
    days = [
        DayContextInput(dayLabel=f"Thứ {i + 2}", occasion="study", tempC=27.0, formalBias=0.2)
        for i in range(7)
    ]
    req = RecommendRequest(
        context=ContextInput(tempC=27.0, days=days),
        planningGoal=PlanningGoalInput(mode="weekly_no_repeat"),
        wardrobe=items,
    )
    res = engine.recommend(req)
    assert len(res.weekly) == 7

    item_lookup = {i.id: i for i in items}
    top_ids = []
    bot_ids = []
    for d in res.weekly:
        assert d.outfit is not None
        t = next((i for i in d.outfit.itemIds if item_lookup[i].cat in ("top", "dress")), None)
        b = next((i for i in d.outfit.itemIds if item_lookup[i].cat in ("pants", "skirt")), None)
        if t:
            top_ids.append(t)
        bot_ids.append(b)
    assert len(top_ids) == len(set(top_ids))  # 0 duplicate tops across 7 days
    for i in range(1, len(bot_ids)):
        if bot_ids[i] is not None and bot_ids[i - 1] is not None:
            assert bot_ids[i] != bot_ids[i - 1]  # 0 adjacent bottom repeats

    # Swap only day 2 while locking all other days
    locked = {d.dayIndex: d.outfit.itemIds for d in res.weekly if d.outfit}
    req_swap = RecommendRequest(
        context=ContextInput(tempC=27.0, days=days),
        planningGoal=PlanningGoalInput(mode="weekly_no_repeat", swapDayIndex=2, lockedDays=locked),
        wardrobe=items,
    )
    res_swap = engine.recommend(req_swap)
    for idx in range(7):
        if idx != 2:
            assert res_swap.weekly[idx].outfit.itemIds == res.weekly[idx].outfit.itemIds


def test_travel_dalat_cir_missing_coat_and_angiang_34c() -> None:
    engine = FashionRecommendationEngine()
    items_no_coat = [i for i in _sample_wardrobe() if i.cat != "outerwear"]
    dalat_days = [
        DayContextInput(dayLabel="Ngày 1", occasion="travel", tempC=14.0),
        DayContextInput(dayLabel="Ngày 2", occasion="travel", tempC=18.0),
        DayContextInput(dayLabel="Ngày 3", occasion="travel", tempC=20.0),
    ]
    res_dalat = engine.recommend(
        RecommendRequest(
            context=ContextInput(tempC=14.0, days=dalat_days),
            planningGoal=PlanningGoalInput(mode="travel_capsule", packMode="minimal"),
            wardrobe=items_no_coat,
        )
    )
    assert res_dalat.travel is not None
    assert len(res_dalat.missingItemsCIR) == 1
    assert res_dalat.missingItemsCIR[0].targetCategory == "outerwear"

    # An Giang 34C modest
    items_full = _sample_wardrobe()
    item_lookup = {i.id: i for i in items_full}
    res_ag = engine.recommend(
        RecommendRequest(
            hardConstraints=HardConstraintsInput(modestRequired=True),
            context=ContextInput(tempC=34.0, days=[DayContextInput(dayLabel="Ngày 1", tempC=34.0)]),
            planningGoal=PlanningGoalInput(mode="travel_capsule", packMode="minimal"),
            wardrobe=items_full,
        )
    )
    assert res_ag.travel is not None
    for iid in res_ag.travel.capsuleItemIds:
        assert not item_lookup[iid].isShort
        assert item_lookup[iid].weight != "heavy"
        assert item_lookup[iid].cat != "outerwear"


def test_fastapi_endpoints() -> None:
    client = TestClient(app)
    h = client.get("/health")
    assert h.status_code == 200
    assert h.json()["status"] == "ok"

    emb = client.post(
        "/ai/embed-garment",
        json={"itemId": "sample_top_cream_shirt", "imageUrl": "https://example.com/a.jpg", "enLabel": "beige shirt"},
    )
    assert emb.status_code == 200
    emb_json = emb.json()
    assert len(emb_json["embeddingInt8Base64"]) == 1024

    items = [i.model_dump() for i in _sample_wardrobe()]
    items[0]["embeddingInt8Base64"] = emb_json["embeddingInt8Base64"]
    items[0]["scale"] = emb_json["scale"]

    rec = client.post(
        "/ai/recommend",
        json={
            "hardConstraints": {"bannedColors": ["black"]},
            "styleQueryEn": "clean campus casual",
            "context": {"tempC": 29.0},
            "planningGoal": {"mode": "single_top3"},
            "wardrobe": items,
        },
    )
    assert rec.status_code == 200
    assert len(rec.json()["outfits"]) == 3
