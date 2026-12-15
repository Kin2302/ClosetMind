import { TRY_ON_HANDOFF_STORAGE_KEY } from './plannerModels';
import type { GarmentItem } from './sampleGarments';
import { ALL_CATEGORY } from './wardrobeCatalog';

export type TryOnModelPresetId = 'female' | 'male';

export interface TryOnModelPreset {
  id: TryOnModelPresetId;
  label: string;
  caption: string;
  assetPath: string;
}

export const TRY_ON_MODEL_PRESETS: readonly TryOnModelPreset[] = [
  {
    id: 'female',
    label: 'Người mẫu nữ',
    caption: 'Dáng chuẩn studio',
    assetPath: '/assets/tryon_models/model_female.jpg',
  },
  {
    id: 'male',
    label: 'Người mẫu nam',
    caption: 'Dáng chuẩn studio',
    assetPath: '/assets/tryon_models/model_male.jpg',
  },
] as const;

export const TRY_ON_CLOTHING_CATEGORIES = [
  'top',
  'pants',
  'skirt',
  'dress',
  'outerwear',
] as const;

export type TryOnClothingCategory = (typeof TRY_ON_CLOTHING_CATEGORIES)[number];

export const TRY_ON_FILTER_CATEGORIES = [
  ALL_CATEGORY,
  ...TRY_ON_CLOTHING_CATEGORIES,
] as const;

export const MAX_TRY_ON_ITEMS = 4;
export const MAX_SESSION_TRY_ON_HISTORY = 6;

export type TryOnPersonMode = 'model' | 'personal';

export interface TryOnHistoryEntry {
  id: string;
  cacheKey: string;
  personLabel: string;
  personMode: TryOnPersonMode;
  modelId: TryOnModelPresetId | null;
  garmentIds: string[];
  garmentNames: string[];
  beforeUrl: string;
  resultUrl: string;
  beforeIsBlob: boolean;
  resultIsBlob: boolean;
  createdAt: number;
}

const CLOTHING_CATEGORY_SET = new Set<string>(TRY_ON_CLOTHING_CATEGORIES);

export function isTryOnClothingSupported(item: Pick<GarmentItem, 'category'>): boolean {
  return CLOTHING_CATEGORY_SET.has(item.category.trim().toLowerCase());
}

export function mapBasicTryOnCategory(
  category: string,
): 'tops' | 'bottoms' | 'one-pieces' | null {
  switch (category.trim().toLowerCase()) {
    case 'top':
      return 'tops';
    case 'pants':
    case 'skirt':
      return 'bottoms';
    case 'dress':
      return 'one-pieces';
    default:
      return null;
  }
}

export function mapOutfitTryOnCategory(
  category: string,
): 'tops' | 'bottoms' | 'one-pieces' | 'outerwear' | null {
  switch (category.trim().toLowerCase()) {
    case 'top':
      return 'tops';
    case 'outerwear':
      return 'outerwear';
    case 'pants':
    case 'skirt':
      return 'bottoms';
    case 'dress':
      return 'one-pieces';
    default:
      return null;
  }
}

function isSlotConflict(incomingCat: string, existingCat: string): boolean {
  switch (incomingCat) {
    case 'top':
      return existingCat === 'top' || existingCat === 'dress';
    case 'pants':
    case 'skirt':
      return existingCat === 'pants' || existingCat === 'skirt' || existingCat === 'dress';
    case 'dress':
      return (
        existingCat === 'dress' ||
        existingCat === 'top' ||
        existingCat === 'pants' ||
        existingCat === 'skirt'
      );
    case 'outerwear':
      return existingCat === 'outerwear';
    default:
      return false;
  }
}

export function applyTryOnSlotSelection(
  current: readonly GarmentItem[],
  target: GarmentItem,
  maxItems: number = MAX_TRY_ON_ITEMS,
): GarmentItem[] {
  const existingIdx = current.findIndex((item) => item.id === target.id);
  if (existingIdx !== -1) {
    return current.filter((_, idx) => idx !== existingIdx);
  }

  if (!isTryOnClothingSupported(target)) {
    return [...current];
  }

  const incomingCat = target.category.trim().toLowerCase();
  const next = current.filter(
    (item) => !isSlotConflict(incomingCat, item.category.trim().toLowerCase()),
  );
  next.push(target);

  if (next.length > maxItems) {
    return next.slice(next.length - maxItems);
  }
  return next;
}

export interface TryOnHandoffResult {
  selected: GarmentItem[];
  skippedUnsupportedCount: number;
  missingCount: number;
}

export function resolveTryOnHandoff(
  pendingIds: readonly string[],
  allItems: readonly GarmentItem[],
): TryOnHandoffResult {
  const byId = new Map<string, GarmentItem>();
  for (const item of allItems) {
    byId.set(item.id, item);
  }

  let selected: GarmentItem[] = [];
  let skippedUnsupportedCount = 0;
  let missingCount = 0;

  for (const id of pendingIds) {
    const item = byId.get(id);
    if (!item) {
      missingCount++;
      continue;
    }
    if (!isTryOnClothingSupported(item)) {
      skippedUnsupportedCount++;
      continue;
    }
    if (selected.some((existing) => existing.id === item.id)) {
      continue;
    }
    selected = applyTryOnSlotSelection(selected, item);
  }

  return { selected, skippedUnsupportedCount, missingCount };
}

export interface TryOnNavigationState {
  tryOnItemIds?: readonly string[];
}

export function extractTryOnRouteStateIds(state: unknown): string[] | null {
  if (!state || typeof state !== 'object') return null;
  const raw = (state as { tryOnItemIds?: unknown }).tryOnItemIds;
  if (!Array.isArray(raw)) return null;
  const ids = raw.filter(
    (v): v is string => typeof v === 'string' && v.trim().length > 0,
  );
  return ids.length > 0 ? ids : null;
}

export function writeTryOnHandoffIds(ids: readonly string[]): void {
  if (typeof window === 'undefined' || ids.length === 0) return;
  try {
    window.sessionStorage.setItem(TRY_ON_HANDOFF_STORAGE_KEY, JSON.stringify(ids));
  } catch {
    // Ignore storage quota errors in restricted browsers
  }
}

export function consumeTryOnHandoffIds(): string[] | null {
  if (typeof window === 'undefined') return null;
  try {
    const raw = window.sessionStorage.getItem(TRY_ON_HANDOFF_STORAGE_KEY);
    if (!raw) return null;
    window.sessionStorage.removeItem(TRY_ON_HANDOFF_STORAGE_KEY);
    const parsed: unknown = JSON.parse(raw);
    if (!Array.isArray(parsed)) return null;
    const ids = parsed.filter((v): v is string => typeof v === 'string' && v.trim().length > 0);
    return ids.length > 0 ? ids : null;
  } catch {
    return null;
  }
}

export function buildTryOnCacheKey(
  personKey: string,
  garments: readonly Pick<GarmentItem, 'id' | 'category' | 'imageUrl' | 'localAssetPath'>[],
): string {
  const tokens = garments
    .map((g) => `${g.id}:${g.category}:${g.imageUrl ?? g.localAssetPath ?? ''}`)
    .sort();
  return `${personKey}|${tokens.join(',')}|flat-lay`;
}

export function upsertTryOnHistory(
  current: readonly TryOnHistoryEntry[],
  entry: TryOnHistoryEntry,
  max: number = MAX_SESSION_TRY_ON_HISTORY,
): { entries: TryOnHistoryEntry[]; evicted: TryOnHistoryEntry[] } {
  const evicted: TryOnHistoryEntry[] = [];
  const remaining: TryOnHistoryEntry[] = [];

  for (const item of current) {
    if (item.cacheKey === entry.cacheKey) {
      const reusesUrls =
        item.resultUrl === entry.resultUrl && item.beforeUrl === entry.beforeUrl;
      if (!reusesUrls) {
        evicted.push(item);
      }
      continue;
    }
    remaining.push(item);
  }

  const combined = [entry, ...remaining];
  if (combined.length > max) {
    evicted.push(...combined.slice(max));
    return { entries: combined.slice(0, max), evicted };
  }

  return { entries: combined, evicted };
}
