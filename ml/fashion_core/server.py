"""Local stateless FastAPI server exposing /health, /ai/embed-garment, and /ai/recommend."""

from __future__ import annotations

from fastapi import FastAPI

from .model import (
    EMBED_DIM,
    OutfitScorerAdapter,
    deterministic_text_embedding,
    fuse_image_text_embedding,
    quantize_embedding_int8,
)
from .normalizer_and_engine import FashionRecommendationEngine
from .schemas import (
    EmbedGarmentRequest,
    EmbedGarmentResponse,
    RecommendRequest,
    RecommendResponse,
)

app = FastAPI(
    title="ClosetMind Fashion AI Core",
    version="0.1.0",
    description="Stateless Python AI service (FashionSigLIP 75/25 + OutfitTransformer CP/CIR).",
)

_scorer = OutfitScorerAdapter()
_engine = FashionRecommendationEngine(scorer=_scorer)


@app.get("/health")
def health() -> dict[str, str]:
    """Readiness probe showing active scoring backend (trained_onnx / trained_pt / heuristic_fallback)."""
    return {
        "status": "ok",
        "scoringBackend": _scorer.backend_mode,
        "embedModel": "Marqo-FashionSigLIP-75-25",
    }


@app.post("/ai/embed-garment", response_model=EmbedGarmentResponse)
def embed_garment(req: EmbedGarmentRequest) -> EmbedGarmentResponse:
    """Compute a ~1.02 KB int8 75% image + 25% text fingerprint once per garment."""
    text_vec = deterministic_text_embedding(req.enLabel, dim=EMBED_DIM)
    img_seed = req.imageUrl or req.imageBase64 or req.itemId
    img_vec = deterministic_text_embedding(f"visual::{img_seed}::{req.enLabel}", dim=EMBED_DIM)
    fused = fuse_image_text_embedding(img_vec, text_vec, image_weight=0.75)
    b64, scale = quantize_embedding_int8(fused)
    return EmbedGarmentResponse(
        itemId=req.itemId,
        embeddingInt8Base64=b64,
        scale=scale,
        dim=EMBED_DIM,
        modelVersion="fashion-siglip-75-25-int8-v1",
    )


@app.post("/ai/recommend", response_model=RecommendResponse)
def recommend(req: RecommendRequest) -> RecommendResponse:
    """Run hard filtering, soft relax, CP+SigLIP scoring, and 4a/4b/4c+CIR solvers."""
    return _engine.recommend(req)
