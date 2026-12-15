"""Stateless FastAPI server exposing /health, /ai/embed-garment, and /ai/recommend."""

from __future__ import annotations

import hmac
import os

from fastapi import Depends, FastAPI, Header, HTTPException

from .embedder import SigLipEmbedderAdapter
from .model import EMBED_DIM, OutfitScorerAdapter, quantize_embedding_int8
from .normalizer_and_engine import FashionRecommendationEngine
from .schemas import (
    LIFE_TAGS,
    EmbedGarmentRequest,
    EmbedGarmentResponse,
    RecommendRequest,
    RecommendResponse,
)


def _verify_service_key(
    x_ai_service_key: str | None = Header(default=None, alias="X-AI-Service-Key"),
) -> None:
    expected = os.getenv("CLOSETMIND_AI_API_KEY", "").strip()
    if not expected:
        return
    if not x_ai_service_key or not hmac.compare_digest(x_ai_service_key, expected):
        raise HTTPException(status_code=401, detail="Thiếu hoặc sai khóa xác thực dịch vụ AI.")


def create_app(
    scorer: OutfitScorerAdapter | None = None,
    embedder: SigLipEmbedderAdapter | None = None,
) -> FastAPI:
    """Create the stateless FastAPI service with injectable scorer and embedder adapters."""
    active_scorer = scorer or OutfitScorerAdapter()
    active_embedder = embedder or SigLipEmbedderAdapter()
    engine = FashionRecommendationEngine(scorer=active_scorer, embedder=active_embedder)

    service = FastAPI(
        title="ClosetMind Fashion AI Core",
        version="0.2.0",
        description="Stateless Python AI service (Marqo-FashionSigLIP 75/25 + OutfitTransformer CP/CIR).",
    )

    @service.get("/health")
    def health() -> dict[str, str | int]:
        return {
            "status": "ok",
            "scoringBackend": active_scorer.backend_mode,
            "embedBackend": active_embedder.backend_mode,
            "lifeTagCount": len(LIFE_TAGS),
        }

    @service.post(
        "/ai/embed-garment",
        response_model=EmbedGarmentResponse,
        dependencies=[Depends(_verify_service_key)],
    )
    def embed_garment(req: EmbedGarmentRequest) -> EmbedGarmentResponse:
        try:
            vec, embed_mode = active_embedder.embed_garment(req.imageUrl, req.imageBase64, req.enLabel)
            b64, scale = quantize_embedding_int8(vec)
            return EmbedGarmentResponse(
                itemId=req.itemId,
                embeddingInt8Base64=b64,
                scale=scale,
                dim=EMBED_DIM,
                modelVersion="marqo-fashionsiglip-75-25-int8-v1",
                embedMode=embed_mode,
            )
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        except Exception as exc:
            raise HTTPException(status_code=500, detail="Không thể tạo dấu vân tay món đồ lúc này.") from exc

    @service.post(
        "/ai/recommend",
        response_model=RecommendResponse,
        dependencies=[Depends(_verify_service_key)],
    )
    def recommend(req: RecommendRequest) -> RecommendResponse:
        try:
            return engine.recommend(req)
        except ValueError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc
        except Exception as exc:
            raise HTTPException(status_code=500, detail="Không thể xử lý gợi ý phối đồ lúc này.") from exc

    return service


app = create_app()
