"""Pydantic v2 JSON contracts for the stateless Python Fashion AI service."""

from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, Field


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
FormalityType = Literal["casual", "smart_casual", "formal"]
WeightType = Literal["light", "medium", "heavy"]
PlanningModeType = Literal["single_top3", "weekly_no_repeat", "travel_capsule"]
PackModeType = Literal["minimal", "balanced", "variety"]


class EmbedGarmentRequest(BaseModel):
    """Input for POST /ai/embed-garment (called once when adding/editing a garment)."""

    itemId: str = Field(min_length=1, max_length=128)
    imageUrl: str | None = None
    imageBase64: str | None = None
    enLabel: str = Field(min_length=1, max_length=300)


class EmbedGarmentResponse(BaseModel):
    """Compact ~1.02 KB fingerprint returned to .NET 10 -> Firestore."""

    itemId: str
    embeddingInt8Base64: str
    scale: float
    dim: int = 768
    modelVersion: str


class WardrobeItemInput(BaseModel):
    """Lightweight garment card sent statelessly from Firestore -> .NET 10 -> Python AI."""

    id: str = Field(min_length=1, max_length=128)
    name: str
    cat: CategoryType
    colors: list[str] = Field(default_factory=list)
    formality: FormalityType = "casual"
    weight: WeightType = "medium"
    isShort: bool = False
    isHoodie: bool = False
    lastWornDays: int = Field(default=7, ge=0)
    styleMemoryScore: float = Field(default=0.0, ge=-1.0, le=1.0)
    embeddingInt8Base64: str | None = None
    scale: float | None = None
    packs: list[str] = Field(default_factory=list)
    enLabel: str | None = None


class HardConstraintsInput(BaseModel):
    """Group 1: Hard rules + conflict resolution inputs."""

    pack: str | None = None
    bannedColors: list[str] = Field(default_factory=list)
    pinnedItemIds: list[str] = Field(default_factory=list)
    dressCodeColors: list[str] = Field(default_factory=list)
    dressCodeName: str | None = None
    presentationMode: bool = False
    modestRequired: bool = False


class DayContextInput(BaseModel):
    """Per-day weather & formality target for weekly or travel planning."""

    dayLabel: str
    occasion: str = "casual"
    tempC: float = 28.0
    formalBias: float = Field(default=0.0, ge=0.0, le=1.0)


class ContextInput(BaseModel):
    """Group 3: Weather & formality context."""

    tempC: float = 28.0
    days: list[DayContextInput] = Field(default_factory=list)


class PlanningGoalInput(BaseModel):
    """Group 4: Solver mode (4a single_top3, 4b weekly_no_repeat, 4c travel_capsule)."""

    mode: PlanningModeType = "single_top3"
    packMode: PackModeType = "minimal"
    excludedOutfits: list[list[str]] = Field(default_factory=list)
    day2Rotation: bool = False
    swapDayIndex: int | None = None
    lockedDays: dict[int, list[str]] = Field(default_factory=dict)


class RecommendRequest(BaseModel):
    """Input for POST /ai/recommend (5 normalized groups)."""

    hardConstraints: HardConstraintsInput = Field(default_factory=HardConstraintsInput)
    styleQueryEn: str = "clean balanced everyday outfit"
    context: ContextInput = Field(default_factory=ContextInput)
    planningGoal: PlanningGoalInput = Field(default_factory=PlanningGoalInput)
    wardrobe: list[WardrobeItemInput] = Field(min_length=1, max_length=250)


class ScoreBreakdown(BaseModel):
    """Transparent 4-component score for every outfit."""

    cp: float
    siglip: float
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
    """One day in the 7-day planner."""

    dayIndex: int
    dayLabel: str
    occasion: str
    tempC: float
    outfit: OutfitCandidateResult | None = None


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
    """Why an item was filtered out in Stage 4.1."""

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
    droppedItems: list[DroppedItemAudit] = Field(default_factory=list)


class RecommendResponse(BaseModel):
    """Output of POST /ai/recommend."""

    status: Literal["ok", "soft_relaxed"] = "ok"
    softRelaxNote: str | None = None
    conflictNotes: list[str] = Field(default_factory=list)
    mode: PlanningModeType
    outfits: list[OutfitCandidateResult] = Field(default_factory=list)
    weekly: list[WeeklyDayResult] = Field(default_factory=list)
    travel: TravelPlanResult | None = None
    missingItemsCIR: list[MissingItemCIR] = Field(default_factory=list)
    debugAudit: DebugAudit
