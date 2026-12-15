import { apiRequestJson } from './apiClient';
import {
  isEmbeddableCategory,
  parseMissingItems,
  parseUnderstood,
  type MissingItemAlert,
} from '../data/fashionAiModels';
import type { GarmentItem } from '../data/sampleGarments';
import {
  MAX_SKIPPED_OUTFITS,
  parseDailyWeather,
  pickBackendItems,
  styleMemoryToRequestJson,
  toBackendOutfitItem,
  toDateKey,
  type PlannerOccasion,
  type StyleMemory,
  type WeeklyDayPlan,
} from '../data/plannerModels';
import {
  normalizePackingMode,
  sanitizeTravelProfile,
  type AgentStepTrace,
  type DestinationSource,
  type PackingModeKey,
  type TravelPackingPlan,
} from '../data/packingModels';

export const TRAVEL_PACK_TIMEOUT_MS = 75_000;

export interface DaySpecInput {
  occasion: PlannerOccasion;
  note?: string;
  anchorItemIds?: readonly string[];
}

interface BackendDayOutfit {
  date?: string;
  occasion?: string;
  itemIds?: unknown;
  explanation?: string;
  styleBadges?: unknown;
  weather?: unknown;
  hasAdjacentRepeat?: boolean;
}

interface BackendDestinationInsight {
  query?: string;
  resolvedName?: string;
  country?: string | null;
  coordinates?: { latitude?: number; longitude?: number } | null;
  vibeSummary?: string;
  dressEtiquette?: string | null;
  suggestedConcepts?: unknown;
  usedLiveSearch?: boolean;
  sources?: unknown;
  travelProfile?: unknown;
}

interface BackendPackingSummary {
  packedItemIds?: unknown;
  uniqueItemCount?: number;
  totalOutfitSlots?: number;
  savedItemCount?: number;
  packingTips?: unknown;
}

interface BackendAgentStep {
  toolName?: string;
  titleVi?: string;
  summaryVi?: string;
  status?: string;
  latencyMs?: number;
}

interface BackendTravelPackResponse {
  destination?: BackendDestinationInsight;
  days?: BackendDayOutfit[];
  packingSummary?: BackendPackingSummary;
  agentSteps?: BackendAgentStep[];
  status?: string;
  notice?: string | null;
  understood?: unknown;
  missingItems?: unknown;
}

interface BackendTravelSwapDayResponse {
  day?: BackendDayOutfit | null;
  agentSteps?: BackendAgentStep[];
  status?: string;
  notice?: string | null;
  understood?: unknown;
  missingItems?: unknown;
}

function readStringArray(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  return raw
    .filter((entry): entry is string => typeof entry === 'string')
    .map((s) => s.trim())
    .filter((s) => s.length > 0);
}

function fromBackendDay(raw: BackendDayOutfit, note: string | null): WeeklyDayPlan {
  return {
    date: typeof raw.date === 'string' ? raw.date : '',
    occasion: typeof raw.occasion === 'string' ? raw.occasion : 'casual',
    note,
    look: {
      itemIds: readStringArray(raw.itemIds),
      explanation: typeof raw.explanation === 'string' ? raw.explanation.trim() : '',
      styleBadges: readStringArray(raw.styleBadges),
    },
    weather: parseDailyWeather(raw.weather),
    hasAdjacentRepeat: raw.hasAdjacentRepeat === true,
    isManuallyEdited: false,
    skippedOutfits: [],
    wornAt: null,
  };
}

function parseSources(raw: unknown): DestinationSource[] {
  if (!Array.isArray(raw)) return [];
  const out: DestinationSource[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== 'object') continue;
    const rec = entry as Record<string, unknown>;
    const title = typeof rec.title === 'string' ? rec.title.trim() : '';
    const url = typeof rec.url === 'string' ? rec.url.trim() : '';
    if (title && url.startsWith('https://')) {
      out.push({ title, url });
    }
  }
  return out.slice(0, 3);
}

function parseAgentSteps(raw: unknown): AgentStepTrace[] {
  if (!Array.isArray(raw)) return [];
  const out: AgentStepTrace[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== 'object') continue;
    const rec = entry as Record<string, unknown>;
    const toolName = typeof rec.toolName === 'string' ? rec.toolName.trim() : '';
    const titleVi = typeof rec.titleVi === 'string' ? rec.titleVi.trim() : '';
    const summaryVi = typeof rec.summaryVi === 'string' ? rec.summaryVi.trim() : '';
    const status = typeof rec.status === 'string' ? rec.status.trim() : 'ok';
    const latencyMs =
      typeof rec.latencyMs === 'number' && Number.isFinite(rec.latencyMs)
        ? Math.max(0, Math.round(rec.latencyMs))
        : 0;
    if (toolName && titleVi) {
      out.push({ toolName, titleVi, summaryVi, status, latencyMs });
    }
  }
  return out.slice(0, 6);
}

export async function generateTravelPack(params: {
  items: readonly GarmentItem[];
  destination: string;
  dayCount: number;
  defaultOccasion: PlannerOccasion;
  dayOverrides?: readonly DaySpecInput[];
  concepts: readonly string[];
  userNeeds: string;
  styleMemory: StyleMemory;
  startDate?: Date;
  packingMode?: PackingModeKey;
  now?: Date;
  signal?: AbortSignal;
}): Promise<{
  plan: TravelPackingPlan;
  status: string;
  understood: string[];
  missingItems: MissingItemAlert[];
}> {
  const start = params.startDate ?? params.now ?? new Date();
  const count = Math.min(7, Math.max(3, params.dayCount));
  const pickedItems = pickBackendItems(params.items, params.styleMemory.avoidedItemIds);
  const validIds = new Set(pickedItems.map((i) => i.id));
  const embeddableIds = new Set(
    pickedItems.filter((i) => isEmbeddableCategory(i.category)).map((i) => i.id),
  );
  const cleanConcepts = params.concepts
    .map((c) => c.trim())
    .filter((c) => c.length > 0)
    .slice(0, 5);
  const cleanNeeds = params.userNeeds.trim().slice(0, 240);
  const safePackingMode = normalizePackingMode(params.packingMode);

  const daysInput = Array.from({ length: count }, (_, i) => {
    const d = new Date(start.getFullYear(), start.getMonth(), start.getDate() + i);
    const override = params.dayOverrides?.[i];
    const occ = override?.occasion ?? params.defaultOccasion;
    const dayNote = (override?.note ?? '').trim().slice(0, 120);
    const anchors = Array.from(
      new Set((override?.anchorItemIds ?? []).filter((id) => embeddableIds.has(id))),
    ).slice(0, 2);
    return {
      date: toDateKey(d),
      occasion: occ,
      ...(dayNote ? { note: dayNote } : {}),
      ...(anchors.length > 0 ? { anchorItemIds: anchors } : {}),
    };
  });

  const notesByDate = new Map(daysInput.map((d) => [d.date, d.note ?? null] as const));

  const response = await apiRequestJson<BackendTravelPackResponse>(
    '/api/stylist-agent/travel-pack',
    {
      method: 'POST',
      timeoutMs: TRAVEL_PACK_TIMEOUT_MS,
      signal: params.signal,
      body: {
        destination: params.destination.trim().slice(0, 120),
        days: daysInput,
        concepts: cleanConcepts,
        ...(cleanNeeds ? { userNeeds: cleanNeeds } : {}),
        packingMode: safePackingMode,
        stylePreset: params.styleMemory.stylePreset,
        styleMemory: styleMemoryToRequestJson(params.styleMemory, validIds),
        items: pickedItems.map(toBackendOutfitItem),
      },
    },
  );

  const days = Array.isArray(response.days)
    ? response.days.map((entry) =>
        fromBackendDay(entry, notesByDate.get(entry.date ?? '') ?? null),
      )
    : [];

  const dest = response.destination ?? {};
  const coords = dest.coordinates;
  const summary = response.packingSummary ?? {};
  const packedItemIds = readStringArray(summary.packedItemIds);

  const plan: TravelPackingPlan = {
    destination: (dest.resolvedName ?? params.destination).trim().slice(0, 120),
    country: typeof dest.country === 'string' && dest.country.trim() ? dest.country.trim() : null,
    latitude: typeof coords?.latitude === 'number' ? coords.latitude : null,
    longitude: typeof coords?.longitude === 'number' ? coords.longitude : null,
    vibeSummary: typeof dest.vibeSummary === 'string' ? dest.vibeSummary.trim() : '',
    dressEtiquette:
      typeof dest.dressEtiquette === 'string' && dest.dressEtiquette.trim()
        ? dest.dressEtiquette.trim()
        : null,
    usedLiveSearch: dest.usedLiveSearch === true,
    sources: parseSources(dest.sources),
    concepts: cleanConcepts,
    userNeeds: cleanNeeds || null,
    days,
    packedItemIds,
    checkedItemIds: [],
    totalOutfitSlots:
      typeof summary.totalOutfitSlots === 'number' ? Math.max(0, summary.totalOutfitSlots) : 0,
    savedItemCount:
      typeof summary.savedItemCount === 'number' ? Math.max(0, summary.savedItemCount) : 0,
    packingTips: readStringArray(summary.packingTips).slice(0, 5),
    agentSteps: parseAgentSteps(response.agentSteps),
    packingMode: safePackingMode,
    travelProfile: sanitizeTravelProfile(dest.travelProfile),
    notice:
      typeof response.notice === 'string' && response.notice.trim().length > 0
        ? response.notice.trim()
        : null,
    createdAt: new Date().toISOString(),
  };

  return {
    plan,
    status: typeof response.status === 'string' ? response.status : 'ok',
    understood: parseUnderstood(response.understood),
    missingItems: parseMissingItems(response.missingItems),
  };
}

export async function swapTravelDay(params: {
  items: readonly GarmentItem[];
  plan: TravelPackingPlan;
  dayIndex: number;
  styleMemory: StyleMemory;
  signal?: AbortSignal;
}): Promise<{
  day: WeeklyDayPlan | null;
  agentSteps: AgentStepTrace[];
  status: string;
  notice: string | null;
  understood: string[];
  missingItems: MissingItemAlert[];
}> {
  const target = params.plan.days[params.dayIndex];
  const pickedItems = pickBackendItems(params.items, params.styleMemory.avoidedItemIds);
  const validIds = new Set(pickedItems.map((i) => i.id));
  const embeddableIds = new Set(
    pickedItems.filter((i) => isEmbeddableCategory(i.category)).map((i) => i.id),
  );

  const currentItemIds = target.look.itemIds.filter((id) => validIds.has(id));
  const previousDayItemIds =
    params.dayIndex > 0
      ? params.plan.days[params.dayIndex - 1].look.itemIds.filter((id) => validIds.has(id))
      : null;
  const nextDayItemIds =
    params.dayIndex < params.plan.days.length - 1
      ? params.plan.days[params.dayIndex + 1].look.itemIds.filter((id) => validIds.has(id))
      : null;

  const excludedOutfits = target.skippedOutfits
    .map((ids) => ids.filter((id) => embeddableIds.has(id)))
    .filter((ids) => ids.length >= 1 && ids.length <= 6)
    .slice(-MAX_SKIPPED_OUTFITS);

  const preferredPackedItemIds = params.plan.packedItemIds
    .filter((id) => validIds.has(id))
    .slice(0, 30);

  const location =
    params.plan.latitude !== null && params.plan.longitude !== null
      ? { latitude: params.plan.latitude, longitude: params.plan.longitude }
      : null;

  const response = await apiRequestJson<BackendTravelSwapDayResponse>(
    '/api/stylist-agent/travel-pack/swap-day',
    {
      method: 'POST',
      timeoutMs: TRAVEL_PACK_TIMEOUT_MS,
      signal: params.signal,
      body: {
        destination: params.plan.destination,
        location,
        targetDay: {
          date: target.date,
          occasion: target.occasion,
          ...(target.note ? { note: target.note } : {}),
        },
        concepts: params.plan.concepts,
        ...(params.plan.userNeeds ? { userNeeds: params.plan.userNeeds } : {}),
        ...(params.plan.vibeSummary
          ? { destinationSummary: params.plan.vibeSummary.slice(0, 400) }
          : {}),
        packingMode: normalizePackingMode(params.plan.packingMode),
        stylePreset: params.styleMemory.stylePreset,
        styleMemory: styleMemoryToRequestJson(params.styleMemory, validIds),
        items: pickedItems.map(toBackendOutfitItem),
        currentItemIds: currentItemIds.length >= 1 ? currentItemIds : target.look.itemIds,
        preferredPackedItemIds,
        excludedOutfits,
        ...(previousDayItemIds && previousDayItemIds.length > 0 ? { previousDayItemIds } : {}),
        ...(nextDayItemIds && nextDayItemIds.length > 0 ? { nextDayItemIds } : {}),
      },
    },
  );

  return {
    day: response.day ? fromBackendDay(response.day, target.note) : null,
    agentSteps: parseAgentSteps(response.agentSteps),
    status: typeof response.status === 'string' ? response.status : 'ok',
    notice:
      typeof response.notice === 'string' && response.notice.trim().length > 0
        ? response.notice.trim()
        : null,
    understood: parseUnderstood(response.understood),
    missingItems: parseMissingItems(response.missingItems),
  };
}
