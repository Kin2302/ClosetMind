"""ClosetMind v2 Fashion AI Core (Marqo-FashionSigLIP 75/25 + OutfitTransformer CP/CIR)."""

from .model import (
    CATEGORY_TO_ID,
    EMBED_DIM,
    OutfitScorerAdapter,
    OutfitTransformer,
    dequantize_embedding_int8,
    export_outfit_transformer_onnx,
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

__all__ = [
    "CATEGORY_TO_ID",
    "EMBED_DIM",
    "EmbedGarmentRequest",
    "EmbedGarmentResponse",
    "FashionRecommendationEngine",
    "OutfitScorerAdapter",
    "OutfitTransformer",
    "RecommendRequest",
    "RecommendResponse",
    "dequantize_embedding_int8",
    "export_outfit_transformer_onnx",
    "fuse_image_text_embedding",
    "quantize_embedding_int8",
]
