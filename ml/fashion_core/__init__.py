"""ClosetMind v2 Fashion AI Core (Marqo-FashionSigLIP 75/25 + OutfitTransformer CP/CIR)."""

from .embedder import SigLipEmbedderAdapter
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
    CORE_CATEGORIES,
    LIFE_TAGS,
    DayPlanInput,
    EmbedGarmentRequest,
    EmbedGarmentResponse,
    OutfitRuleInput,
    PlanningGoalInput,
    RecommendRequest,
    RecommendResponse,
    SoftPreferenceInput,
    WardrobeItemInput,
    WeatherInput,
)

__all__ = [
    "CATEGORY_TO_ID",
    "CORE_CATEGORIES",
    "EMBED_DIM",
    "LIFE_TAGS",
    "DayPlanInput",
    "EmbedGarmentRequest",
    "EmbedGarmentResponse",
    "FashionRecommendationEngine",
    "OutfitRuleInput",
    "OutfitScorerAdapter",
    "OutfitTransformer",
    "PlanningGoalInput",
    "RecommendRequest",
    "RecommendResponse",
    "SigLipEmbedderAdapter",
    "SoftPreferenceInput",
    "WardrobeItemInput",
    "WeatherInput",
    "dequantize_embedding_int8",
    "export_outfit_transformer_onnx",
    "fuse_image_text_embedding",
    "quantize_embedding_int8",
]
