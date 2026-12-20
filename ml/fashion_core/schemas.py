"""Pydantic v2 JSON contracts and 22-tag taxonomy for the stateless Python Fashion AI service."""

from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, Field, model_validator

CORE_CATEGORIES: tuple[str, ...] = ("top", "pants", "skirt", "dress", "outerwear", "shoes")

CategoryType = Literal[
    "top",
    "pants",
    "skirt",
    "dress",
    "outerwear",
    "shoes",
    "accessory",
    "unknown",
]
RuleCategoryType = Literal["all", "top", "pants", "skirt", "dress", "outerwear", "shoes"]
ColorCode = Literal[
    "black",
    "white",
    "gray",
    "beige",
    "brown",
    "red",
    "orange",
    "yellow",
    "green",
    "blue",
    "purple",
    "pink",
    "other",
]
PatternCode = Literal["solid", "striped", "plaid", "polka_dot", "floral", "graphic", "other"]
FitCode = Literal["slim", "regular", "relaxed", "oversized"]
FormalityType = Literal["casual", "smart_casual", "formal"]
WeightType = Literal["light", "medium", "heavy"]
GenderPreferenceType = Literal["any", "men", "women"]
OccasionCode = Literal["study", "work", "casual", "date", "formal_event", "active", "cultural"]

# 22 canonical lifeTags across 5 practical dimensions (shared by vision recognition, LLM rule parser, and engine).
LIFE_TAGS: tuple[str, ...] = (
    # 1. Coverage & Length (5)
    "mini_short",
    "midi_maxi",
    "cropped_or_open",
    "sheer_delicate",
    "modest_covered",
    # 2. Silhouette & Layering (5)
    "structured_tailored",
    "lounge_street_hoodie",
    "active_sportswear",
    "dressy_statement",
    "easy_layering",
    # 3. Weather, Rain & Fabric (5)
    "rain_friendly",
    "rain_sensitive",
    "breathable_hot",
    "wind_cold_shield",
    "sun_uv_shield",
    # 4. Footwear & Terrain (4)
    "walkable_comfort",
    "high_heels",
    "open_toe_beach",
    "closed_toe_formal",
    # 5. Gender Fit (3)
    "menswear",
    "womenswear",
    "unisex",
)

LifeTag = Literal[
    "mini_short",
    "midi_maxi",
    "cropped_or_open",
    "sheer_delicate",
    "modest_covered",
    "structured_tailored",
    "lounge_street_hoodie",
    "active_sportswear",
    "dressy_statement",
    "easy_layering",
    "rain_friendly",
    "rain_sensitive",
    "breathable_hot",
    "wind_cold_shield",
    "sun_uv_shield",
    "walkable_comfort",
    "high_heels",
    "open_toe_beach",
    "closed_toe_formal",
    "menswear",
    "womenswear",
    "unisex",
]

RuleFieldType = Literal["category", "colors", "pattern", "fit", "formality", "weatherWeight", "lifeTags", "keyword"]
SoftFieldType = Literal["colors", "pattern", "fit", "formality", "weatherWeight", "lifeTags", "keyword"]

VALID_RULE_VALUES: dict[str, frozenset[str]] = {
    "category": frozenset(CORE_CATEGORIES),
    "colors": frozenset(
        {"black", "white", "gray", "beige", "brown", "red", "orange", "yellow", "green", "blue", "purple", "pink", "other"}
    ),
    "pattern": frozenset({"solid", "striped", "plaid", "polka_dot", "floral", "graphic", "other", "patterned"}),
    "fit": frozenset({"slim", "regular", "relaxed", "oversized"}),
    "formality": frozenset({"casual", "smart_casual", "formal"}),
    "weatherWeight": frozenset({"light", "medium", "heavy"}),
    "lifeTags": frozenset(LIFE_TAGS),
}

PlanningModeType = Literal["single_top3", "weekly_no_repeat", "travel_capsule"]
PackModeType = Literal["minimal", "balanced", "variety"]


class EmbedGarmentRequest(BaseModel):
    """Input for POST /ai/embed-garment (called once when adding/editing a garment)."""

    itemId: str = Field(min_length=1, max_length=128)
    imageUrl: str | None = Field(default=None, max_length=1000)
    imageBase64: str | None = None
    enLabel: str = Field(min_length=1, max_length=400)


class EmbedGarmentResponse(BaseModel):
    """Compact ~1.00 KB int8 fingerprint returned to .NET 10 -> Firestore."""

    itemId: str
    embeddingInt8Base64: str
    scale: float
    dim: int = 768
    modelVersion: str
    embedMode: Literal["image_text_75_25", "text_only_100"]


class OutfitRuleInput(BaseModel):
    """Generalized require/exclude rule over stored attributes, 22 lifeTags, or free keywords."""

    mode: Literal["require", "exclude"]
    category: RuleCategoryType = "all"
    field: RuleFieldType
    value: str = Field(min_length=1, max_length=60)

    @model_validator(mode="after")
    def _validate_value_in_vocabulary(self) -> OutfitRuleInput:
        normalized = self.value.strip().lower()
        if not normalized:
            raise ValueError("Giá trị luật không được để trống.")
        if self.field != "keyword":
            allowed = VALID_RULE_VALUES[self.field]
            if normalized not in allowed:
                raise ValueError(f"Giá trị '{self.value}' không hợp lệ cho trường '{self.field}'.")
        self.value = normalized
        return self


class SoftPreferenceInput(BaseModel):
    """Soft scoring preference (prefer/avoid) that boosts or penalizes without dropping items."""

    direction: Literal["prefer", "avoid"]
    field: SoftFieldType
    value: str = Field(min_length=1, max_length=60)
    weight: float = Field(default=0.06, ge=0.01, le=0.15)

    @model_validator(mode="after")
    def _validate_value_in_vocabulary(self) -> SoftPreferenceInput:
        normalized = self.value.strip().lower()
        if not normalized:
            raise ValueError("Giá trị ưu tiên không được để trống.")
        if self.field != "keyword":
            allowed = VALID_RULE_VALUES[self.field]
            if normalized not in allowed:
                raise ValueError(f"Giá trị '{self.value}' không hợp lệ cho trường '{self.field}'.")
        self.value = normalized
        return self


class WeatherInput(BaseModel):
    """4-metric daily weather context from Open-Meteo."""

    tempMinC: float = Field(default=25.0, ge=-30.0, le=55.0)
    tempMaxC: float = Field(default=30.0, ge=-30.0, le=55.0)
    rainProb: int = Field(default=0, ge=0, le=100)
    uvMax: float = Field(default=5.0, ge=0.0, le=16.0)

    @model_validator(mode="after")
    def _normalize_temp_range(self) -> WeatherInput:
        if self.tempMaxC < self.tempMinC:
            self.tempMinC, self.tempMaxC = self.tempMaxC, self.tempMinC
        return self


class DayPlanInput(BaseModel):
    """Unified per-day context (1 day for single_top3; 3-7 days for weekly/travel)."""

    dayLabel: str = Field(default="Hôm nay", min_length=1, max_length=60)
    occasion: str = Field(default="casual", min_length=1, max_length=40)
    weather: WeatherInput = Field(default_factory=WeatherInput)
    hardRules: list[OutfitRuleInput] = Field(default_factory=list, max_length=30)
    dressCodeColors: list[ColorCode] = Field(default_factory=list, max_length=6)
    dressCodeName: str | None = Field(default=None, max_length=80)
    softPreferences: list[SoftPreferenceInput] = Field(default_factory=list, max_length=20)
    styleQueryEn: str = Field(default="clean balanced everyday outfit", min_length=1, max_length=400)
    pinnedItemIds: list[str] = Field(default_factory=list, max_length=2)
    genderPreference: GenderPreferenceType = "any"
    stylePreset: str | None = Field(default=None, max_length=40)
    slotQueriesEn: dict[str, str] = Field(default_factory=dict)


class PlanningGoalInput(BaseModel):
    """Solver mode, exclusions across all 3 flows, swap state, and must-pack items."""

    mode: PlanningModeType = "single_top3"
    packMode: PackModeType = "minimal"
    excludedOutfits: list[list[str]] = Field(default_factory=list, max_length=50)
    day2Rotation: bool = False
    swapDayIndex: int | None = None
    lockedDays: dict[int, list[str]] = Field(default_factory=dict)
    preferredPackedItemIds: list[str] = Field(default_factory=list, max_length=30)
    candidatePoolSize: int = Field(default=12, ge=3, le=20)


class WardrobeItemInput(BaseModel):
    """Lightweight garment card sent statelessly from Firestore -> .NET 10 -> Python AI."""

    id: str = Field(min_length=1, max_length=128)
    name: str = Field(min_length=1, max_length=120)
    cat: CategoryType
    colors: list[str] = Field(default_factory=list)
    pattern: PatternCode | None = None
    fit: FitCode | None = None
    formality: FormalityType = "casual"
    weatherWeight: WeightType = "medium"
    lifeTags: list[LifeTag] = Field(default_factory=list, max_length=22)
    occasions: list[OccasionCode] = Field(default_factory=list, max_length=7)
    lastWornDays: int = Field(default=7, ge=0)
    styleMemoryScore: float = Field(default=0.0, ge=-1.0, le=1.0)
    embeddingInt8Base64: str | None = None
    scale: float | None = None
    enLabel: str | None = None


class RecommendRequest(BaseModel):
    """Input for POST /ai/recommend."""

    days: list[DayPlanInput] = Field(min_length=1, max_length=7)
    planningGoal: PlanningGoalInput = Field(default_factory=PlanningGoalInput)
    wardrobe: list[WardrobeItemInput] = Field(min_length=1, max_length=250)


class ScoreBreakdown(BaseModel):
    """Transparent 5-pillar score for every outfit."""

    cp: float
    siglip: float
    rules: float = 0.0
    weather: float
    memory: float
    penalty: float = 0.0
    total: float


class OutfitCandidateResult(BaseModel):
    """Single recommended outfit with item IDs and breakdown."""

    itemIds: list[str]
    itemNames: list[str]
    scores: ScoreBreakdown


class WeeklyDayResult(BaseModel):
    """One day in the weekly or travel planner."""

    dayIndex: int
    dayLabel: str
    occasion: str
    weather: WeatherInput
    outfit: OutfitCandidateResult | None = None
    candidates: list[OutfitCandidateResult] = Field(default_factory=list)


class TravelPlanResult(BaseModel):
    """Capsule wardrobe summary + per-day looks."""

    capsuleItemIds: list[str]
    capsuleItemNames: list[str]
    totalWearSlots: int
    savedItemsCount: int
    days: list[WeeklyDayResult]


class MissingItemCIR(BaseModel):
    """Complementary Item Retrieval alert when wardrobe lacks an essential slot."""

    targetCategory: CategoryType
    reason: str
    suggestedQueryEn: str
    queryEmbeddingInt8Base64: str | None = None
    queryScale: float | None = None


class DroppedItemAudit(BaseModel):
    """Why an item was filtered out."""

    id: str
    name: str
    reasons: list[str]


class DebugAudit(BaseModel):
    """Inspection metadata for integration & verification."""

    rawCount: int
    keptCount: int
    droppedCount: int
    candidateCount: int
    scoringBackend: str
    embedBackend: str
    droppedItems: list[DroppedItemAudit] = Field(default_factory=list)


class RecommendResponse(BaseModel):
    """Output of POST /ai/recommend."""

    status: Literal["ok", "soft_relaxed", "exhausted", "insufficient_wardrobe"] = "ok"
    notice: str | None = None
    softRelaxNote: str | None = None
    conflictNotes: list[str] = Field(default_factory=list)
    mode: PlanningModeType
    outfits: list[OutfitCandidateResult] = Field(default_factory=list)
    weekly: list[WeeklyDayResult] = Field(default_factory=list)
    travel: TravelPlanResult | None = None
    missingItemsCIR: list[MissingItemCIR] = Field(default_factory=list)
    debugAudit: DebugAudit
