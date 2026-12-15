"""Comprehensive unit, ONNX parity, SSRF, 200-item perf, and FastAPI tests for Fashion AI Core."""

from __future__ import annotations

import base64
import io
import time
from pathlib import Path

import numpy as np
import onnxruntime as ort
import pytest
import torch
from fastapi.testclient import TestClient
from PIL import Image
from pydantic import ValidationError

from ml.fashion_core.embedder import SigLipEmbedderAdapter
from ml.fashion_core.model import (
    EMBED_DIM,
    OutfitScorerAdapter,
    OutfitTransformer,
    export_outfit_transformer_onnx,
    fuse_image_text_embedding,
    quantize_embedding_int8,
    dequantize_embedding_int8,
)
from ml.fashion_core.normalizer_and_engine import FashionRecommendationEngine
from ml.fashion_core.schemas import (
    LIFE_TAGS,
    DayPlanInput,
    OutfitRuleInput,
    PlanningGoalInput,
    RecommendRequest,
    SoftPreferenceInput,
    WardrobeItemInput,
    WeatherInput,
)
from ml.fashion_core.server import create_app


def _surrogate_engine() -> FashionRecommendationEngine:
    return FashionRecommendationEngine(
        scorer=OutfitScorerAdapter(),
        embedder=SigLipEmbedderAdapter(mode="surrogate"),
    )


def _sample_wardrobe() -> list[WardrobeItemInput]:
    return [
        WardrobeItemInput(
            id="t1", name="Áo thun trắng", cat="top", colors=["white"], pattern="solid", fit="regular",
            formality="casual", weatherWeight="light", lifeTags=["modest_covered", "breathable_hot", "unisex"], lastWornDays=2,
        ),
        WardrobeItemInput(
            id="t2", name="Áo sơ mi be", cat="top", colors=["beige"], pattern="solid", fit="regular",
            formality="smart_casual", weatherWeight="light", lifeTags=["structured_tailored", "modest_covered", "womenswear"], lastWornDays=5,
        ),
        WardrobeItemInput(
            id="t3", name="Áo polo navy", cat="top", colors=["blue"], pattern="solid", fit="regular",
            formality="smart_casual", weatherWeight="medium", lifeTags=["structured_tailored", "modest_covered", "menswear"], lastWornDays=9,
        ),
        WardrobeItemInput(
            id="t4", name="Blouse hồng", cat="top", colors=["pink"], pattern="solid", fit="relaxed",
            formality="smart_casual", weatherWeight="light", lifeTags=["dressy_statement", "womenswear"], lastWornDays=8,
        ),
        WardrobeItemInput(
            id="t5", name="Áo cổ lọ đen", cat="top", colors=["black"], pattern="solid", fit="slim",
            formality="formal", weatherWeight="heavy", lifeTags=["wind_cold_shield", "modest_covered", "unisex"], lastWornDays=20,
        ),
        WardrobeItemInput(
            id="t6", name="Hoodie xám", cat="top", colors=["gray"], pattern="solid", fit="oversized",
            formality="casual", weatherWeight="heavy", lifeTags=["lounge_street_hoodie", "wind_cold_shield", "unisex"], lastWornDays=6,
        ),
        WardrobeItemInput(
            id="b1", name="Quần kaki be", cat="pants", colors=["beige"], pattern="solid", fit="regular",
            formality="smart_casual", weatherWeight="light", lifeTags=["modest_covered", "walkable_comfort", "unisex"], lastWornDays=3,
        ),
        WardrobeItemInput(
            id="b2", name="Quần tây đen", cat="pants", colors=["black"], pattern="solid", fit="regular",
            formality="formal", weatherWeight="medium", lifeTags=["structured_tailored", "modest_covered", "unisex"], lastWornDays=7,
        ),
        WardrobeItemInput(
            id="b3", name="Chân váy midi nâu", cat="skirt", colors=["brown"], pattern="solid", fit="relaxed",
            formality="smart_casual", weatherWeight="light", lifeTags=["midi_maxi", "modest_covered", "womenswear"], lastWornDays=14,
        ),
        WardrobeItemInput(
            id="b4", name="Chân váy ngắn đen", cat="skirt", colors=["black"], pattern="solid", fit="slim",
            formality="casual", weatherWeight="light", lifeTags=["mini_short", "womenswear"], lastWornDays=11,
        ),
        WardrobeItemInput(
            id="d1", name="Đầm lụa đen", cat="dress", colors=["black"], pattern="solid", fit="slim",
            formality="formal", weatherWeight="light", lifeTags=["dressy_statement", "midi_maxi", "rain_sensitive", "womenswear"], lastWornDays=15,
        ),
        WardrobeItemInput(
            id="o1", name="Trench coat be", cat="outerwear", colors=["beige"], pattern="solid", fit="regular",
            formality="smart_casual", weatherWeight="heavy", lifeTags=["wind_cold_shield", "easy_layering", "rain_friendly", "unisex"], lastWornDays=25,
        ),
        WardrobeItemInput(
            id="s1", name="Sneaker trắng", cat="shoes", colors=["white"], pattern="solid",
            formality="casual", weatherWeight="light", lifeTags=["walkable_comfort", "rain_sensitive", "unisex"], lastWornDays=1,
        ),
        WardrobeItemInput(
            id="s2", name="Giày loafer nâu", cat="shoes", colors=["brown"], pattern="solid",
            formality="smart_casual", weatherWeight="medium", lifeTags=["closed_toe_formal", "rain_friendly", "unisex"], lastWornDays=10,
        ),
        WardrobeItemInput(
            id="s3", name="Cao gót đen", cat="shoes", colors=["black"], pattern="solid",
            formality="formal", weatherWeight="light", lifeTags=["high_heels", "dressy_statement", "womenswear"], lastWornDays=12,
        ),
        WardrobeItemInput(
            id="a1", name="Túi đeo chéo đen", cat="accessory", colors=["black"], pattern="solid",
            formality="casual", weatherWeight="light", lifeTags=["unisex"], lastWornDays=4,
        ),
    ]


def test_int8_quantization_roundtrip_and_size() -> None:
    rng = np.random.default_rng(42)
    vec = rng.standard_normal(EMBED_DIM).astype(np.float32)
    vec = vec / np.linalg.norm(vec)

    b64, scale = quantize_embedding_int8(vec)
    assert len(b64) == 1024

    restored = dequantize_embedding_int8(b64, scale)
    assert float(np.dot(vec, restored)) > 0.998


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
    ort_cp = cp_sess.run(["cp_logits"], {"item_embs": embs.numpy(), "item_cats": cats.numpy(), "padding_mask": mask.numpy()})[0]
    assert np.allclose(pt_cp, ort_cp, atol=1e-4)

    cir_sess = ort.InferenceSession(str(cir_path), providers=["CPUExecutionProvider"])
    ort_cir = cir_sess.run(
        ["cir_query"],
        {"item_embs": embs.numpy(), "item_cats": cats.numpy(), "target_cat": target.numpy(), "padding_mask": mask.numpy()},
    )[0]
    assert np.allclose(pt_cir, ort_cir, atol=1e-4)


def test_life_tags_count_and_rule_validation() -> None:
    assert len(LIFE_TAGS) == 22
    assert len(set(LIFE_TAGS)) == 22

    rule = OutfitRuleInput(mode="exclude", category="all", field="lifeTags", value="mini_short")
    assert rule.value == "mini_short"

    with pytest.raises(ValidationError):
        OutfitRuleInput(mode="exclude", category="all", field="lifeTags", value="unknown_made_up_tag")


def test_embed_ssrf_blocked_and_text_only_mode() -> None:
    client = TestClient(create_app(embedder=SigLipEmbedderAdapter(mode="surrogate")))

    bad_urls = [
        "http://res.cloudinary.com/demo/image/upload/sample.jpg",
        "https://127.0.0.1/secret.jpg",
        "https://169.254.169.254/latest/meta-data",
        "https://evil.example.com/a.jpg",
        "https://user:pass@res.cloudinary.com/demo/a.jpg",
    ]
    for bad in bad_urls:
        resp = client.post("/ai/embed-garment", json={"itemId": "x1", "imageUrl": bad, "enLabel": "white cotton shirt"})
        assert resp.status_code == 400

    text_only = client.post("/ai/embed-garment", json={"itemId": "x2", "enLabel": "beige linen trousers"})
    assert text_only.status_code == 200
    t_json = text_only.json()
    assert t_json["embedMode"] == "text_only_100"
    assert len(t_json["embeddingInt8Base64"]) == 1024

    buf = io.BytesIO()
    Image.new("RGB", (16, 16), color=(240, 235, 220)).save(buf, format="PNG")
    b64_img = base64.b64encode(buf.getvalue()).decode("ascii")
    img_resp = client.post(
        "/ai/embed-garment",
        json={"itemId": "x3", "imageBase64": b64_img, "enLabel": "cream oxford shirt"},
    )
    assert img_resp.status_code == 200
    assert img_resp.json()["embedMode"] == "image_text_75_25"


def test_general_rules_life_tags_old_items_and_ignore_accessories() -> None:
    engine = _surrogate_engine()
    items = _sample_wardrobe()
    # Legacy item with empty lifeTags must NOT be dropped by lifeTags exclusion
    legacy_top = WardrobeItemInput(
        id="t_legacy", name="Áo sơ mi cũ", cat="top", colors=["white"], formality="smart_casual", weatherWeight="light", lifeTags=[]
    )
    items.append(legacy_top)

    req = RecommendRequest(
        days=[
            DayPlanInput(
                occasion="cultural",
                hardRules=[
                    OutfitRuleInput(mode="exclude", category="all", field="lifeTags", value="mini_short"),
                    OutfitRuleInput(mode="exclude", category="all", field="lifeTags", value="high_heels"),
                ],
                styleQueryEn="modest covered comfortable temple visit",
            )
        ],
        planningGoal=PlanningGoalInput(mode="single_top3"),
        wardrobe=items,
    )
    res = engine.recommend(req)
    assert res.status == "ok"
    assert len(res.outfits) >= 1
    dropped_ids = {d.id for d in res.debugAudit.droppedItems}
    assert "a1" in dropped_ids  # accessory skipped
    assert "b4" in dropped_ids  # mini_short dropped
    assert "s3" in dropped_ids  # high_heels dropped
    assert "t_legacy" not in dropped_ids  # legacy empty lifeTags preserved
    for o in res.outfits:
        assert "a1" not in o.itemIds
        assert "b4" not in o.itemIds
        assert "s3" not in o.itemIds


def test_conflict_resolution_and_soft_relax() -> None:
    engine = _surrogate_engine()
    items = _sample_wardrobe()

    req_conflict = RecommendRequest(
        days=[
            DayPlanInput(
                occasion="work",
                hardRules=[
                    OutfitRuleInput(mode="exclude", category="all", field="colors", value="black"),
                    OutfitRuleInput(mode="exclude", category="all", field="lifeTags", value="lounge_street_hoodie"),
                ],
                dressCodeColors=["black", "white"],
                dressCodeName="B: Đen–Trắng",
                styleQueryEn="crisp white presentation outfit",
            )
        ],
        planningGoal=PlanningGoalInput(mode="single_top3"),
        wardrobe=items,
    )
    res = engine.recommend(req_conflict)
    assert len(res.conflictNotes) == 1
    assert len(res.outfits) >= 1
    for o in res.outfits:
        assert "t6" not in o.itemIds  # hoodie excluded

    all_colors = ["white", "beige", "black", "blue", "brown", "pink", "gray"]
    req_empty = RecommendRequest(
        days=[
            DayPlanInput(
                weather=WeatherInput(tempMinC=30.0, tempMaxC=35.0, rainProb=0, uvMax=9.0),
                hardRules=[
                    *[OutfitRuleInput(mode="exclude", category="all", field="colors", value=c) for c in all_colors],
                    OutfitRuleInput(mode="exclude", category="all", field="lifeTags", value="mini_short"),
                ],
            )
        ],
        planningGoal=PlanningGoalInput(mode="single_top3"),
        wardrobe=items,
    )
    res_rel = engine.recommend(req_empty)
    assert res_rel.status == "soft_relaxed"
    assert res_rel.softRelaxNote is not None
    item_lookup = {i.id: i for i in items}
    for o in res_rel.outfits:
        for iid in o.itemIds:
            assert "mini_short" not in item_lookup[iid].lifeTags
            assert item_lookup[iid].weatherWeight != "heavy"
            assert item_lookup[iid].cat != "outerwear"


def test_weather_4_metrics_rain_and_diurnal_swing() -> None:
    engine = _surrogate_engine()
    items = [
        WardrobeItemInput(
            id="t1", name="Áo sơ mi trắng", cat="top", colors=["white"], formality="smart_casual", weatherWeight="light",
            lifeTags=["structured_tailored"],
        ),
        WardrobeItemInput(
            id="b1", name="Quần tây đen", cat="pants", colors=["black"], formality="smart_casual", weatherWeight="medium",
            lifeTags=["structured_tailored"],
        ),
        WardrobeItemInput(
            id="s_wet", name="Sneaker trắng vải", cat="shoes", colors=["white"], formality="casual", weatherWeight="light",
            lifeTags=["rain_sensitive"],
        ),
        WardrobeItemInput(
            id="s_dry", name="Loafer chống thấm", cat="shoes", colors=["black"], formality="smart_casual", weatherWeight="medium",
            lifeTags=["rain_friendly"],
        ),
        WardrobeItemInput(
            id="o_layer", name="Blazer dễ tháo", cat="outerwear", colors=["black"], formality="smart_casual", weatherWeight="medium",
            lifeTags=["easy_layering"],
        ),
    ]
    res_rain = engine.recommend(
        RecommendRequest(
            days=[DayPlanInput(weather=WeatherInput(tempMinC=15.0, tempMaxC=26.0, rainProb=85, uvMax=3.0))],
            planningGoal=PlanningGoalInput(mode="single_top3"),
            wardrobe=items,
        )
    )
    assert len(res_rain.outfits) >= 1
    top_pick = res_rain.outfits[0]
    assert "s_dry" in top_pick.itemIds
    assert "o_layer" in top_pick.itemIds


def test_thin_wardrobe_without_shoes() -> None:
    engine = _surrogate_engine()
    dress_only = [
        WardrobeItemInput(id="d1", name="Váy liền be", cat="dress", colors=["beige"], formality="smart_casual", weatherWeight="light")
    ]
    res = engine.recommend(RecommendRequest(days=[DayPlanInput()], wardrobe=dress_only))
    assert res.status == "ok"
    assert len(res.outfits) == 1
    assert res.outfits[0].itemIds == ["d1"]
    assert res.notice is not None and "giày" in res.notice.lower()


def test_single_top3_pin_swap_and_exhausted() -> None:
    engine = _surrogate_engine()
    mini_wardrobe = [
        WardrobeItemInput(id="t1", name="Áo trắng", cat="top", colors=["white"]),
        WardrobeItemInput(id="b1", name="Quần đen", cat="pants", colors=["black"]),
        WardrobeItemInput(id="b2", name="Quần be", cat="pants", colors=["beige"]),
        WardrobeItemInput(id="s1", name="Giày trắng", cat="shoes", colors=["white"]),
    ]
    first = engine.recommend(
        RecommendRequest(
            days=[DayPlanInput(pinnedItemIds=["t1"])],
            planningGoal=PlanningGoalInput(mode="single_top3"),
            wardrobe=mini_wardrobe,
        )
    )
    assert len(first.outfits) == 2
    assert all("t1" in o.itemIds for o in first.outfits)

    exhausted = engine.recommend(
        RecommendRequest(
            days=[DayPlanInput(pinnedItemIds=["t1"])],
            planningGoal=PlanningGoalInput(
                mode="single_top3",
                excludedOutfits=[o.itemIds for o in first.outfits],
            ),
            wardrobe=mini_wardrobe,
        )
    )
    assert exhausted.status == "exhausted"
    assert exhausted.outfits == []
    assert exhausted.notice is not None


def test_weekly_per_day_rules_and_swap_with_excluded() -> None:
    engine = _surrogate_engine()
    items = _sample_wardrobe()
    days = [
        DayPlanInput(
            dayLabel="Thứ 2", occasion="work",
            hardRules=[OutfitRuleInput(mode="exclude", category="all", field="lifeTags", value="lounge_street_hoodie")],
        ),
        DayPlanInput(
            dayLabel="Thứ 3", occasion="cultural",
            hardRules=[OutfitRuleInput(mode="exclude", category="all", field="lifeTags", value="mini_short")],
        ),
        DayPlanInput(dayLabel="Thứ 4", occasion="casual"),
    ]
    res = engine.recommend(RecommendRequest(days=days, planningGoal=PlanningGoalInput(mode="weekly_no_repeat"), wardrobe=items))
    assert len(res.weekly) == 3
    assert "t6" not in res.weekly[0].outfit.itemIds  # Day 1 excluded hoodie
    assert "b4" not in res.weekly[1].outfit.itemIds  # Day 2 excluded mini_short

    locked = {d.dayIndex: d.outfit.itemIds for d in res.weekly if d.outfit}
    old_day1 = locked[1]
    res_swap = engine.recommend(
        RecommendRequest(
            days=days,
            planningGoal=PlanningGoalInput(
                mode="weekly_no_repeat",
                swapDayIndex=1,
                lockedDays=locked,
                excludedOutfits=[old_day1],
            ),
            wardrobe=items,
        )
    )
    assert res_swap.weekly[0].outfit.itemIds == locked[0]
    assert res_swap.weekly[2].outfit.itemIds == locked[2]
    assert res_swap.weekly[1].outfit is not None
    assert sorted(res_swap.weekly[1].outfit.itemIds) != sorted(old_day1)


def test_travel_smart_capsule_axis_preferred_swap_and_cir() -> None:
    engine = _surrogate_engine()
    # Put weak pants first in list and versatile/preferred pants later to prove smart axis selection (not bots[:1])
    wardrobe = [
        WardrobeItemInput(id="b_first_weak", name="Quần ngắn hồng", cat="pants", colors=["pink"], lifeTags=["mini_short"]),
        WardrobeItemInput(id="t1", name="Áo sơ mi trắng", cat="top", colors=["white"], formality="smart_casual"),
        WardrobeItemInput(id="t2", name="Áo thun be", cat="top", colors=["beige"], formality="casual"),
        WardrobeItemInput(id="t3", name="Áo polo xanh", cat="top", colors=["blue"], formality="smart_casual"),
        WardrobeItemInput(id="b_versatile", name="Quần tây đen đa năng", cat="pants", colors=["black"], formality="smart_casual"),
        WardrobeItemInput(id="s1", name="Sneaker trắng", cat="shoes", colors=["white"], formality="casual"),
    ]
    dalat_days = [
        DayPlanInput(dayLabel="Ngày 1", occasion="travel", weather=WeatherInput(tempMinC=14.0, tempMaxC=22.0)),
        DayPlanInput(dayLabel="Ngày 2", occasion="travel", weather=WeatherInput(tempMinC=16.0, tempMaxC=24.0)),
        DayPlanInput(dayLabel="Ngày 3", occasion="travel", weather=WeatherInput(tempMinC=15.0, tempMaxC=23.0)),
    ]
    res = engine.recommend(
        RecommendRequest(
            days=dalat_days,
            planningGoal=PlanningGoalInput(
                mode="travel_capsule",
                packMode="minimal",
                preferredPackedItemIds=["b_versatile"],
            ),
            wardrobe=wardrobe,
        )
    )
    assert res.travel is not None
    assert "b_versatile" in res.travel.capsuleItemIds
    assert len(res.missingItemsCIR) == 1
    assert res.missingItemsCIR[0].targetCategory == "outerwear"

    locked = {d.dayIndex: d.outfit.itemIds for d in res.travel.days if d.outfit}
    old_day0 = locked[0]
    res_swap = engine.recommend(
        RecommendRequest(
            days=dalat_days,
            planningGoal=PlanningGoalInput(
                mode="travel_capsule",
                packMode="minimal",
                swapDayIndex=0,
                lockedDays=locked,
                excludedOutfits=[old_day0],
                preferredPackedItemIds=["b_versatile"],
            ),
            wardrobe=wardrobe,
        )
    )
    assert res_swap.travel is not None
    assert res_swap.travel.days[0].outfit is not None
    assert sorted(res_swap.travel.days[0].outfit.itemIds) != sorted(old_day0)


def test_200_item_wardrobe_performance_under_1s() -> None:
    engine = _surrogate_engine()
    colors = ["black", "white", "beige", "blue", "brown", "gray"]
    cats = ["top"] * 70 + ["pants"] * 45 + ["skirt"] * 20 + ["dress"] * 20 + ["shoes"] * 20 + ["outerwear"] * 15 + ["accessory"] * 10
    assert len(cats) == 200
    wardrobe = [
        WardrobeItemInput(
            id=f"item_{idx}",
            name=f"Món đồ {idx}",
            cat=cat,  # type: ignore[arg-type]
            colors=[colors[idx % len(colors)]],
            formality="smart_casual" if idx % 2 == 0 else "casual",
            weatherWeight="light" if idx % 3 == 0 else "medium",
            lastWornDays=(idx * 3) % 40,
        )
        for idx, cat in enumerate(cats)
    ]
    req = RecommendRequest(
        days=[DayPlanInput(weather=WeatherInput(tempMinC=20.0, tempMaxC=29.0, rainProb=20, uvMax=6.0))],
        planningGoal=PlanningGoalInput(mode="single_top3"),
        wardrobe=wardrobe,
    )
    # Warmup once so ONNX session buffers are initialized
    _ = engine.recommend(req)

    t0 = time.perf_counter()
    res = engine.recommend(req)
    elapsed = time.perf_counter() - t0
    assert len(res.outfits) == 3
    assert elapsed < 1.0, f"200-item solve took {elapsed:.3f}s (>= 1.0s)"


def test_fastapi_health_recommend_and_service_key(monkeypatch: pytest.MonkeyPatch) -> None:
    client = TestClient(create_app(embedder=SigLipEmbedderAdapter(mode="surrogate")))
    h = client.get("/health")
    assert h.status_code == 200
    assert h.json()["lifeTagCount"] == 22

    monkeypatch.setenv("CLOSETMIND_AI_API_KEY", "unit-test-secret-key")
    unauth = client.post("/ai/embed-garment", json={"itemId": "k1", "enLabel": "white shirt"})
    assert unauth.status_code == 401
    auth_ok = client.post(
        "/ai/embed-garment",
        headers={"X-AI-Service-Key": "unit-test-secret-key"},
        json={"itemId": "k1", "enLabel": "white shirt"},
    )
    assert auth_ok.status_code == 200
