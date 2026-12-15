import { Timestamp } from 'firebase/firestore';
import type { GarmentItem } from './sampleGarments';
import {
  weeklyDayFromFirestore,
  weeklyDayToFirestore,
  type PlannerOccasion,
  type WeeklyDayPlan,
} from './plannerModels';

export type TravelOccasion = Exclude<PlannerOccasion, 'study'>;

export const TRAVEL_OCCASIONS: readonly TravelOccasion[] = [
  'casual',
  'work',
  'date',
  'formal_event',
  'active',
  'cultural',
];

export const TRAVEL_OCCASION_LABELS: Record<TravelOccasion, string> = {
  casual: 'Dạo chơi',
  work: 'Công tác',
  date: 'Ăn tối / Hẹn hò',
  formal_event: 'Tiệc / Sự kiện',
  active: 'Vận động / Trekking',
  cultural: 'Chùa chiền / Văn hóa',
};

export function travelOccasionLabel(key: string): string {
  return Object.prototype.hasOwnProperty.call(TRAVEL_OCCASION_LABELS, key)
    ? TRAVEL_OCCASION_LABELS[key as TravelOccasion]
    : TRAVEL_OCCASION_LABELS.casual;
}

export const POPULAR_TRAVEL_DESTINATIONS = [
  'Đà Lạt',
  'Hội An',
  'Phú Quốc',
  'Sa Pa',
  'Đà Nẵng',
  'Nha Trang',
  'Huế',
  'Hà Nội',
] as const;

export const TRAVEL_CONCEPT_PRESETS = [
  'Cà phê gỗ Vintage',
  'Biển & Resort',
  'Phố cổ / Chùa chiền',
  'Khám phá năng động',
  'Thành thị tối giản',
] as const;

export const MAX_PACKING_ITEMS = 40;
export const MAX_PACKING_CONCEPTS = 5;
export const MAX_PACKING_SOURCES = 3;
export const MAX_PACKING_TIPS = 5;
export const MAX_AGENT_STEPS = 6;
export const DEFAULT_PACKING_MODE = 'balanced' as const;

export type PackingModeKey = 'minimal' | 'balanced' | 'variety';

export const PACKING_MODE_ORDER: readonly PackingModeKey[] = [
  'minimal',
  'balanced',
  'variety',
];

export const PACKING_MODE_LABELS: Record<PackingModeKey, string> = {
  minimal: 'Xách tay gọn nhẹ',
  balanced: 'Cân bằng',
  variety: 'Đa dạng chụp ảnh',
};

export function isValidPackingMode(val: unknown): val is PackingModeKey {
  return typeof val === 'string' && Object.prototype.hasOwnProperty.call(PACKING_MODE_LABELS, val);
}

export function normalizePackingMode(val: unknown): PackingModeKey {
  return isValidPackingMode(val) ? val : DEFAULT_PACKING_MODE;
}

export interface DestinationTravelProfile {
  climateNuance: string;
  terrainAndFootwear: string;
  culturalDressCode: string | null;
  photoPalette: string[];
  essentialHints: string[];
}

export interface DestinationSource {
  title: string;
  url: string;
}

export interface AgentStepTrace {
  toolName: string;
  titleVi: string;
  summaryVi: string;
  status: string;
  latencyMs: number;
}

export interface TravelPackingPlan {
  destination: string;
  country: string | null;
  latitude: number | null;
  longitude: number | null;
  vibeSummary: string;
  dressEtiquette: string | null;
  usedLiveSearch: boolean;
  sources: DestinationSource[];
  concepts: string[];
  userNeeds: string | null;
  days: WeeklyDayPlan[];
  packedItemIds: string[];
  checkedItemIds: string[];
  totalOutfitSlots: number;
  savedItemCount: number;
  packingTips: string[];
  agentSteps: AgentStepTrace[];
  packingMode: PackingModeKey;
  travelProfile: DestinationTravelProfile | null;
  notice: string | null;
  createdAt: string;
}

const PACKING_CATEGORY_ORDER: Record<string, number> = {
  outerwear: 0,
  top: 1,
  dress: 2,
  pants: 3,
  skirt: 4,
  shoes: 5,
  accessory: 6,
  unknown: 7,
};

function readStringArray(raw: unknown, maxItems: number, maxLen = 128): string[] {
  if (!Array.isArray(raw)) return [];
  const seen = new Set<string>();
  const out: string[] = [];
  for (const entry of raw) {
    if (typeof entry !== 'string') continue;
    const trimmed = entry.trim().slice(0, maxLen);
    if (!trimmed || seen.has(trimmed)) continue;
    seen.add(trimmed);
    out.push(trimmed);
    if (out.length >= maxItems) break;
  }
  return out;
}

function sanitizeNullableString(raw: unknown, maxLen: number): string | null {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  return trimmed.length > 0 ? trimmed.slice(0, maxLen) : null;
}

function sanitizeNumberInRange(raw: unknown, min: number, max: number): number | null {
  if (typeof raw !== 'number' || !Number.isFinite(raw)) return null;
  if (raw < min || raw > max) return null;
  return raw;
}

function sanitizeSources(raw: unknown): DestinationSource[] {
  if (!Array.isArray(raw)) return [];
  const seen = new Set<string>();
  const out: DestinationSource[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== 'object') continue;
    const rec = entry as Record<string, unknown>;
    const title = typeof rec.title === 'string' ? rec.title.trim().slice(0, 120) : '';
    const url = typeof rec.url === 'string' ? rec.url.trim() : '';
    if (!title || url.length < 12 || url.length > 500 || !url.startsWith('https://')) {
      continue;
    }
    if (seen.has(url)) continue;
    seen.add(url);
    out.push({ title, url });
    if (out.length >= MAX_PACKING_SOURCES) break;
  }
  return out;
}

function sanitizeAgentSteps(raw: unknown): AgentStepTrace[] {
  if (!Array.isArray(raw)) return [];
  const out: AgentStepTrace[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== 'object') continue;
    const rec = entry as Record<string, unknown>;
    const toolName = typeof rec.toolName === 'string' ? rec.toolName.trim().slice(0, 60) : '';
    const titleVi = typeof rec.titleVi === 'string' ? rec.titleVi.trim().slice(0, 80) : '';
    const summaryVi = typeof rec.summaryVi === 'string' ? rec.summaryVi.trim().slice(0, 200) : '';
    const status = typeof rec.status === 'string' ? rec.status.trim().slice(0, 24) : 'ok';
    const latencyMs =
      typeof rec.latencyMs === 'number' && Number.isFinite(rec.latencyMs)
        ? Math.max(0, Math.round(rec.latencyMs))
        : 0;
    if (!toolName || !titleVi) continue;
    out.push({ toolName, titleVi, summaryVi, status, latencyMs });
    if (out.length >= MAX_AGENT_STEPS) break;
  }
  return out;
}

export function sanitizeTravelProfile(raw: unknown): DestinationTravelProfile | null {
  if (!raw || typeof raw !== 'object') return null;
  const rec = raw as Record<string, unknown>;
  const climateNuance = sanitizeNullableString(rec.climateNuance, 400) ?? '';
  const terrainAndFootwear = sanitizeNullableString(rec.terrainAndFootwear, 400) ?? '';
  const culturalDressCode = sanitizeNullableString(rec.culturalDressCode, 400);
  const photoPalette = readStringArray(rec.photoPalette, 8, 60);
  const essentialHints = readStringArray(rec.essentialHints, 8, 120);
  if (
    !climateNuance &&
    !terrainAndFootwear &&
    !culturalDressCode &&
    photoPalette.length === 0 &&
    essentialHints.length === 0
  ) {
    return null;
  }
  return {
    climateNuance,
    terrainAndFootwear,
    culturalDressCode,
    photoPalette,
    essentialHints,
  };
}

export function packingPlanToFirestore(
  plan: TravelPackingPlan,
  now: Timestamp = Timestamp.now(),
): Record<string, unknown> {
  const days = plan.days.slice(0, 7).map(weeklyDayToFirestore);
  const destination = (plan.destination.trim() || 'Chuyến đi').slice(0, 120);
  const vibeSummary = plan.vibeSummary.trim().slice(0, 500);
  const packedItemIds = readStringArray(plan.packedItemIds, MAX_PACKING_ITEMS);
  const packedSet = new Set(packedItemIds);
  const checkedItemIds = readStringArray(plan.checkedItemIds, MAX_PACKING_ITEMS).filter((id) =>
    packedSet.has(id),
  );
  const totalOutfitSlots = Math.min(100, Math.max(0, Math.trunc(plan.totalOutfitSlots)));
  const savedItemCount = Math.min(100, Math.max(0, Math.trunc(plan.savedItemCount)));
  const createdAt = (plan.createdAt || new Date().toISOString()).slice(0, 64);

  return {
    destination,
    country: sanitizeNullableString(plan.country, 80),
    latitude: sanitizeNumberInRange(plan.latitude, -90, 90),
    longitude: sanitizeNumberInRange(plan.longitude, -180, 180),
    vibeSummary,
    dressEtiquette: sanitizeNullableString(plan.dressEtiquette, 300),
    usedLiveSearch: plan.usedLiveSearch === true,
    sources: sanitizeSources(plan.sources),
    concepts: readStringArray(plan.concepts, MAX_PACKING_CONCEPTS, 40),
    userNeeds: sanitizeNullableString(plan.userNeeds, 240),
    days,
    packedItemIds,
    checkedItemIds,
    totalOutfitSlots,
    savedItemCount,
    packingTips: readStringArray(plan.packingTips, MAX_PACKING_TIPS, 240),
    agentSteps: sanitizeAgentSteps(plan.agentSteps).map((s) => ({
      toolName: s.toolName,
      titleVi: s.titleVi,
      summaryVi: s.summaryVi,
      status: s.status,
      latencyMs: s.latencyMs,
    })),
    packingMode: normalizePackingMode(plan.packingMode),
    travelProfile: sanitizeTravelProfile(plan.travelProfile),
    notice: sanitizeNullableString(plan.notice, 1000),
    createdAt: createdAt.length >= 10 ? createdAt : new Date().toISOString(),
    updatedAt: now,
  };
}

export function packingPlanFromFirestore(
  data: Record<string, unknown> | undefined | null,
): TravelPackingPlan | null {
  if (!data || !Array.isArray(data.days)) return null;
  const days: WeeklyDayPlan[] = [];
  for (const entry of data.days) {
    if (entry && typeof entry === 'object') {
      days.push(weeklyDayFromFirestore(entry as Record<string, unknown>));
    }
  }
  if (days.length === 0) return null;

  const destination = sanitizeNullableString(data.destination, 120);
  if (!destination) return null;

  const packedItemIds = readStringArray(data.packedItemIds, MAX_PACKING_ITEMS);
  const packedSet = new Set(packedItemIds);
  const checkedItemIds = readStringArray(data.checkedItemIds, MAX_PACKING_ITEMS).filter((id) =>
    packedSet.has(id),
  );

  return {
    destination,
    country: sanitizeNullableString(data.country, 80),
    latitude: sanitizeNumberInRange(data.latitude, -90, 90),
    longitude: sanitizeNumberInRange(data.longitude, -180, 180),
    vibeSummary: typeof data.vibeSummary === 'string' ? data.vibeSummary.trim().slice(0, 500) : '',
    dressEtiquette: sanitizeNullableString(data.dressEtiquette, 300),
    usedLiveSearch: data.usedLiveSearch === true,
    sources: sanitizeSources(data.sources),
    concepts: readStringArray(data.concepts, MAX_PACKING_CONCEPTS, 40),
    userNeeds: sanitizeNullableString(data.userNeeds, 240),
    days,
    packedItemIds,
    checkedItemIds,
    totalOutfitSlots:
      typeof data.totalOutfitSlots === 'number' && Number.isFinite(data.totalOutfitSlots)
        ? Math.min(100, Math.max(0, Math.trunc(data.totalOutfitSlots)))
        : 0,
    savedItemCount:
      typeof data.savedItemCount === 'number' && Number.isFinite(data.savedItemCount)
        ? Math.min(100, Math.max(0, Math.trunc(data.savedItemCount)))
        : 0,
    packingTips: readStringArray(data.packingTips, MAX_PACKING_TIPS, 240),
    agentSteps: sanitizeAgentSteps(data.agentSteps),
    packingMode: normalizePackingMode(data.packingMode),
    travelProfile: sanitizeTravelProfile(data.travelProfile),
    notice: sanitizeNullableString(data.notice, 1000),
    createdAt:
      typeof data.createdAt === 'string' && data.createdAt.trim().length >= 10
        ? data.createdAt.trim().slice(0, 64)
        : new Date().toISOString(),
  };
}

export function recomputePackingStats(
  days: readonly WeeklyDayPlan[],
  checkedItemIds: readonly string[],
  itemsById: ReadonlyMap<string, GarmentItem>,
): {
  packedItemIds: string[];
  checkedItemIds: string[];
  totalOutfitSlots: number;
  savedItemCount: number;
  wearDaysById: ReadonlyMap<string, number>;
} {
  const wearDaysById = new Map<string, number>();
  let totalOutfitSlots = 0;

  for (const day of days) {
    totalOutfitSlots += day.look.itemIds.length;
    const daySeen = new Set<string>();
    for (const id of day.look.itemIds) {
      if (!id || daySeen.has(id)) continue;
      daySeen.add(id);
      wearDaysById.set(id, (wearDaysById.get(id) ?? 0) + 1);
    }
  }

  const packedItemIds = Array.from(wearDaysById.keys())
    .sort((a, b) => {
      const rankA = PACKING_CATEGORY_ORDER[itemsById.get(a)?.category ?? 'unknown'] ?? 99;
      const rankB = PACKING_CATEGORY_ORDER[itemsById.get(b)?.category ?? 'unknown'] ?? 99;
      if (rankA !== rankB) return rankA - rankB;
      const wearDiff = (wearDaysById.get(b) ?? 0) - (wearDaysById.get(a) ?? 0);
      if (wearDiff !== 0) return wearDiff;
      return a.localeCompare(b);
    })
    .slice(0, MAX_PACKING_ITEMS);

  const packedSet = new Set(packedItemIds);
  const nextChecked = Array.from(new Set(checkedItemIds)).filter((id) => packedSet.has(id));
  const savedItemCount = Math.max(0, totalOutfitSlots - packedItemIds.length);

  return {
    packedItemIds,
    checkedItemIds: nextChecked,
    totalOutfitSlots,
    savedItemCount,
    wearDaysById,
  };
}
