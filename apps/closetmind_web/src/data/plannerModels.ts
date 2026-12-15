import { Timestamp } from 'firebase/firestore';
import {
  isValidEmbedScale,
  sanitizeEnLabel,
  sanitizeLifeTags,
} from './fashionAiModels';
import type { GarmentItem } from './sampleGarments';

export const DEFAULT_STYLE_PRESET = 'auto' as const;
export const DEFAULT_CITY_ID = 'hcm' as const;
export const NO_WEATHER_CITY_ID = 'none' as const;
export const DEFAULT_GENDER_PREFERENCE = 'any' as const;

export type GenderPreferenceKey = 'any' | 'men' | 'women';

export const GENDER_PREFERENCE_ORDER: readonly GenderPreferenceKey[] = [
  'any',
  'men',
  'women',
];

export const GENDER_PREFERENCE_LABELS: Record<GenderPreferenceKey, string> = {
  any: 'Mọi kiểu',
  men: 'Đồ nam',
  women: 'Đồ nữ',
};

export type StylePresetKey =
  | 'auto'
  | 'minimalist'
  | 'smart_casual'
  | 'korean_soft'
  | 'streetwear'
  | 'old_money';

export const STYLE_PRESET_ORDER: readonly StylePresetKey[] = [
  'auto',
  'minimalist',
  'smart_casual',
  'korean_soft',
  'streetwear',
  'old_money',
];

export const STYLE_PRESETS: Record<StylePresetKey, string> = {
  auto: 'Tự động theo tủ',
  minimalist: 'Tối giản',
  smart_casual: 'Thanh lịch linh hoạt',
  korean_soft: 'Hàn Quốc nhẹ nhàng',
  streetwear: 'Đường phố năng động',
  old_money: 'Cổ điển tinh tế',
};

export interface CityOption {
  id: string;
  label: string;
  latitude: number;
  longitude: number;
}

export const PLANNER_CITIES: readonly CityOption[] = [
  { id: 'hcm', label: 'TP. Hồ Chí Minh', latitude: 10.7769, longitude: 106.7009 },
  { id: 'hanoi', label: 'Hà Nội', latitude: 21.0285, longitude: 105.8542 },
  { id: 'danang', label: 'Đà Nẵng', latitude: 16.0544, longitude: 108.2022 },
  { id: 'dalat', label: 'Đà Lạt', latitude: 11.9404, longitude: 108.4583 },
  { id: 'cantho', label: 'Cần Thơ', latitude: 10.0452, longitude: 105.7469 },
  { id: 'haiphong', label: 'Hải Phòng', latitude: 20.8449, longitude: 106.6881 },
  { id: 'hue', label: 'Huế', latitude: 16.4637, longitude: 107.5909 },
  { id: 'nhatrang', label: 'Nha Trang', latitude: 12.2388, longitude: 109.1967 },
];

export const VALID_STYLE_MEMORY_COLORS = [
  'black',
  'white',
  'gray',
  'beige',
  'brown',
  'red',
  'orange',
  'yellow',
  'green',
  'blue',
  'purple',
  'pink',
] as const;

export const ALLOWED_STYLE_MEMORY_KEYS = [
  'stylePreset',
  'cityId',
  'genderPreference',
  'likedOutfits',
  'preferredColors',
  'preferredStyleTags',
  'avoidedItemIds',
  'updatedAt',
] as const;

export const ALLOWED_WEEKLY_PLAN_KEYS = [
  'days',
  'notice',
  'createdAt',
  'updatedAt',
] as const;

export const MAX_OUTFIT_ITEMS = 6;
export const MAX_LIKED_OUTFITS = 10;
export const MAX_PREFERRED_COLORS = 5;
export const MAX_STYLE_TAGS = 10;
export const MAX_TAG_LENGTH = 40;
export const MAX_AVOIDED_ITEMS = 20;
export const MAX_SKIPPED_OUTFITS = 10;
export const MAX_BACKEND_ITEMS = 200;
export const MAX_PLAN_NOTICE_LENGTH = 500;

export const TRY_ON_HANDOFF_STORAGE_KEY = 'closetmind:pendingTryOnItemIds';

export const PLANNER_OCCASIONS = [
  'study',
  'work',
  'casual',
  'date',
  'formal_event',
  'active',
  'cultural',
] as const;
export type PlannerOccasion = (typeof PLANNER_OCCASIONS)[number];

export const ADD_CATEGORY_ORDER = [
  'outerwear',
  'shoes',
  'accessory',
  'top',
  'pants',
  'skirt',
  'dress',
] as const;

export interface StyleMemory {
  stylePreset: StylePresetKey;
  cityId: string;
  genderPreference: GenderPreferenceKey;
  likedOutfits: string[][];
  preferredColors: string[];
  preferredStyleTags: string[];
  avoidedItemIds: string[];
}

export interface DailyWeather {
  tempMinC: number;
  tempMaxC: number;
  precipitationProbability: number | null;
  conditionCode: string;
  conditionVi: string;
  apparentTempMinC?: number | null;
  apparentTempMaxC?: number | null;
  windSpeedMaxKmh?: number | null;
  uvIndexMax?: number | null;
}

export interface OutfitLook {
  itemIds: string[];
  explanation: string;
  styleBadges: string[];
}

export interface WeeklyDayPlan {
  date: string;
  occasion: string;
  note: string | null;
  look: OutfitLook;
  weather: DailyWeather | null;
  hasAdjacentRepeat: boolean;
  isManuallyEdited: boolean;
  skippedOutfits: string[][];
  wornAt: string | null;
}

export interface WeeklyPlan {
  days: WeeklyDayPlan[];
  notice: string | null;
  createdAt: string;
}

export function createDefaultStyleMemory(): StyleMemory {
  return {
    stylePreset: DEFAULT_STYLE_PRESET,
    cityId: DEFAULT_CITY_ID,
    genderPreference: DEFAULT_GENDER_PREFERENCE,
    likedOutfits: [],
    preferredColors: [],
    preferredStyleTags: [],
    avoidedItemIds: [],
  };
}

export function cityById(id: string): CityOption | null {
  for (const city of PLANNER_CITIES) {
    if (city.id === id) return city;
  }
  return null;
}

export function cityLabel(id: string): string {
  if (id === NO_WEATHER_CITY_ID) return 'Không dùng thời tiết';
  return cityById(id)?.label ?? 'TP. Hồ Chí Minh';
}

export function isValidStylePreset(key: string): key is StylePresetKey {
  return Object.prototype.hasOwnProperty.call(STYLE_PRESETS, key);
}

export function isValidGenderPreference(key: string): key is GenderPreferenceKey {
  return Object.prototype.hasOwnProperty.call(GENDER_PREFERENCE_LABELS, key);
}

export function presetLabel(key: string): string {
  if (isValidStylePreset(key)) {
    return STYLE_PRESETS[key];
  }
  return STYLE_PRESETS[DEFAULT_STYLE_PRESET];
}

export function toDateKey(date: Date): string {
  const y = String(date.getFullYear()).padStart(4, '0');
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function parseDateKey(key: string): Date | null {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(key.trim());
  if (!match) return null;
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const parsed = new Date(year, month - 1, day);
  if (
    parsed.getFullYear() !== year ||
    parsed.getMonth() !== month - 1 ||
    parsed.getDate() !== day
  ) {
    return null;
  }
  return parsed;
}

const WEEKDAY_SHORT = ['CN', 'T2', 'T3', 'T4', 'T5', 'T6', 'T7'] as const;
const WEEKDAY_FULL = [
  'Chủ nhật',
  'Thứ Hai',
  'Thứ Ba',
  'Thứ Tư',
  'Thứ Năm',
  'Thứ Sáu',
  'Thứ Bảy',
] as const;

export function formatVietnameseDayLabel(dateStr: string): {
  shortWeekday: string;
  fullWeekday: string;
  shortDate: string;
} {
  const parsed = parseDateKey(dateStr);
  if (!parsed) {
    return {
      shortWeekday: 'Ngày',
      fullWeekday: dateStr,
      shortDate: dateStr,
    };
  }
  const dayIdx = parsed.getDay();
  const dd = String(parsed.getDate()).padStart(2, '0');
  const mm = String(parsed.getMonth() + 1).padStart(2, '0');
  return {
    shortWeekday: WEEKDAY_SHORT[dayIdx],
    fullWeekday: WEEKDAY_FULL[dayIdx],
    shortDate: `${dd}/${mm}`,
  };
}

function distinctStrings(items: readonly string[]): string[] {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const raw of items) {
    const clean = raw.trim();
    if (!clean || seen.has(clean)) continue;
    seen.add(clean);
    out.push(clean);
  }
  return out;
}

export function sameIdSet(a: readonly string[], b: readonly string[]): boolean {
  const sa = new Set(a);
  const sb = new Set(b);
  if (sa.size !== sb.size) return false;
  for (const id of sa) {
    if (!sb.has(id)) return false;
  }
  return true;
}

export function isOutfitLiked(memory: StyleMemory, itemIds: readonly string[]): boolean {
  if (itemIds.length < 1) return false;
  return memory.likedOutfits.some((saved) => sameIdSet(saved, itemIds));
}

export function canMakeOutfit(items: readonly GarmentItem[]): boolean {
  const cats = new Set(items.map((e) => e.category));
  const hasBottom = cats.has('pants') || cats.has('skirt');
  return (cats.has('top') && hasBottom) || cats.has('dress');
}

export function isValidOutfitIds(
  ids: readonly string[],
  byId: ReadonlyMap<string, GarmentItem>,
): boolean {
  const unique = distinctStrings(ids);
  if (unique.length !== ids.length) return false;
  if (unique.length < 1 || unique.length > MAX_OUTFIT_ITEMS) return false;
  const cats = new Set<string>();
  for (const id of unique) {
    const item = byId.get(id);
    if (!item) return false;
    cats.add(item.category);
  }
  const hasBottom = cats.has('pants') || cats.has('skirt');
  return (cats.has('top') && hasBottom) || cats.has('dress');
}

export function canRemoveGarmentFromOutfit(
  ids: readonly string[],
  targetId: string,
  byId: ReadonlyMap<string, GarmentItem>,
): boolean {
  if (!ids.includes(targetId)) return false;
  const remaining = ids.filter((id) => id !== targetId);
  return isValidOutfitIds(remaining, byId);
}

export function pruneDayAgainstWardrobe(
  day: WeeklyDayPlan,
  validIds: ReadonlySet<string>,
): { valid: boolean; missingCount: number } {
  let missingCount = 0;
  for (const id of day.look.itemIds) {
    if (!validIds.has(id)) missingCount += 1;
  }
  const valid = day.look.itemIds.length >= 1 && missingCount === 0;
  return { valid, missingCount };
}

export function pickBackendItems(
  all: readonly GarmentItem[],
  avoidedIds: readonly string[],
): GarmentItem[] {
  if (all.length <= MAX_BACKEND_ITEMS) return [...all];
  const skip = new Set(avoidedIds);
  const sorted = [...all].sort((a, b) => {
    const byAvoid = (skip.has(a.id) ? 1 : 0) - (skip.has(b.id) ? 1 : 0);
    if (byAvoid !== 0) return byAvoid;
    return b.updatedAt.getTime() - a.updatedAt.getTime();
  });
  return sorted.slice(0, MAX_BACKEND_ITEMS);
}

export function toBackendOutfitItem(item: GarmentItem) {
  const enLabel = sanitizeEnLabel(item.enLabel);
  const lifeTags = sanitizeLifeTags(item.lifeTags);
  const hasVec =
    typeof item.embeddingInt8Base64 === 'string' &&
    item.embeddingInt8Base64.length > 0 &&
    item.embeddingInt8Base64.length <= 2048;

  return {
    itemId: item.id,
    name: item.name,
    category: item.category,
    subcategory: item.subcategory,
    colors: item.colors.slice(0, 5),
    pattern: item.pattern,
    fit: item.fit,
    formality: item.formality,
    weatherWeight: item.weatherWeight,
    details: item.details.slice(0, 6),
    styleTags: item.styleTags.slice(0, 5),
    occasions: item.occasions.slice(0, 7),
    isFavorite: item.isFavorite,
    wearCount: item.wearCount,
    ...(item.lastWornAt ? { lastWornAt: item.lastWornAt.toISOString() } : {}),
    ...(enLabel ? { enLabel } : {}),
    ...(lifeTags.length > 0 ? { lifeTags } : {}),
    ...(hasVec ? { embeddingInt8Base64: item.embeddingInt8Base64 } : {}),
    ...(isValidEmbedScale(item.scale) ? { scale: item.scale } : {}),
  };
}

const VALID_COLOR_SET = new Set<string>(VALID_STYLE_MEMORY_COLORS);

export function sanitizeStyleMemory(
  memory: StyleMemory,
  validItemIds?: ReadonlySet<string>,
): StyleMemory {
  const hasWardrobeFilter = validItemIds !== undefined && validItemIds.size > 0;
  const liked: string[][] = [];
  for (const raw of memory.likedOutfits) {
    const ids = distinctStrings(raw);
    if (ids.length < 1 || ids.length > MAX_OUTFIT_ITEMS) continue;
    if (hasWardrobeFilter && !ids.every((id) => validItemIds.has(id))) continue;
    if (liked.some((existing) => sameIdSet(existing, ids))) continue;
    liked.push(ids);
    if (liked.length >= MAX_LIKED_OUTFITS) break;
  }

  const preferredColors = distinctStrings(memory.preferredColors)
    .map((c) => c.toLowerCase())
    .filter((c) => VALID_COLOR_SET.has(c))
    .slice(0, MAX_PREFERRED_COLORS);

  const preferredStyleTags = distinctStrings(memory.preferredStyleTags)
    .filter((tag) => tag.length <= MAX_TAG_LENGTH)
    .slice(0, MAX_STYLE_TAGS);

  const avoidedItemIds = distinctStrings(memory.avoidedItemIds)
    .filter((id) => !hasWardrobeFilter || validItemIds.has(id))
    .slice(0, MAX_AVOIDED_ITEMS);

  const stylePreset = isValidStylePreset(memory.stylePreset)
    ? memory.stylePreset
    : DEFAULT_STYLE_PRESET;

  const cityId =
    memory.cityId === NO_WEATHER_CITY_ID || cityById(memory.cityId) !== null
      ? memory.cityId
      : DEFAULT_CITY_ID;

  const genderPreference = isValidGenderPreference(memory.genderPreference)
    ? memory.genderPreference
    : DEFAULT_GENDER_PREFERENCE;

  return {
    stylePreset,
    cityId,
    genderPreference,
    likedOutfits: liked,
    preferredColors,
    preferredStyleTags,
    avoidedItemIds,
  };
}

export function styleMemoryToRequestJson(
  memory: StyleMemory,
  validItemIds: ReadonlySet<string>,
) {
  const clean = sanitizeStyleMemory(memory, validItemIds);
  return {
    // shortcut: Backend StyleMemory.Validate requires 2..6 IDs; filter >=2 until Backend relaxes to 1..6
    likedOutfits: clean.likedOutfits.filter((ids) => ids.length >= 2),
    preferredStyleTags: clean.preferredStyleTags,
    preferredColors: clean.preferredColors,
    avoidedItemIds: clean.avoidedItemIds,
    genderPreference: clean.genderPreference,
  };
}

export function styleMemoryToFirestore(
  memory: StyleMemory,
  now: Timestamp = Timestamp.now(),
): Record<string, unknown> {
  const clean = sanitizeStyleMemory(memory);
  return {
    stylePreset: clean.stylePreset,
    cityId: clean.cityId,
    genderPreference: clean.genderPreference,
    likedOutfits: clean.likedOutfits.map((ids) => ({ ids })),
    preferredColors: clean.preferredColors,
    preferredStyleTags: clean.preferredStyleTags,
    avoidedItemIds: clean.avoidedItemIds,
    updatedAt: now,
  };
}

function readStringArray(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  return raw
    .filter((entry): entry is string => typeof entry === 'string')
    .map((s) => s.trim())
    .filter((s) => s.length > 0);
}

export function styleMemoryFromFirestore(
  data: Record<string, unknown> | undefined | null,
): StyleMemory {
  if (!data) return createDefaultStyleMemory();
  const likedOutfits: string[][] = [];
  if (Array.isArray(data.likedOutfits)) {
    for (const entry of data.likedOutfits) {
      if (entry && typeof entry === 'object' && 'ids' in entry) {
        const ids = readStringArray((entry as { ids: unknown }).ids);
        if (ids.length > 0) likedOutfits.push(ids);
      }
    }
  }

  return sanitizeStyleMemory({
    stylePreset:
      typeof data.stylePreset === 'string' && isValidStylePreset(data.stylePreset)
        ? data.stylePreset
        : DEFAULT_STYLE_PRESET,
    cityId: typeof data.cityId === 'string' ? data.cityId : DEFAULT_CITY_ID,
    genderPreference:
      typeof data.genderPreference === 'string' && isValidGenderPreference(data.genderPreference)
        ? data.genderPreference
        : DEFAULT_GENDER_PREFERENCE,
    likedOutfits,
    preferredColors: readStringArray(data.preferredColors),
    preferredStyleTags: readStringArray(data.preferredStyleTags),
    avoidedItemIds: readStringArray(data.avoidedItemIds),
  });
}

function readOptionalFiniteNumber(raw: unknown): number | null {
  return typeof raw === 'number' && Number.isFinite(raw) ? raw : null;
}

export function parseDailyWeather(raw: unknown): DailyWeather | null {
  if (!raw || typeof raw !== 'object') return null;
  const rec = raw as Record<string, unknown>;
  const tempMinC = typeof rec.tempMinC === 'number' ? rec.tempMinC : null;
  const tempMaxC = typeof rec.tempMaxC === 'number' ? rec.tempMaxC : null;
  if (tempMinC === null || tempMaxC === null) return null;
  const precip =
    typeof rec.precipitationProbability === 'number'
      ? Math.round(rec.precipitationProbability)
      : null;
  const apparentTempMinC = readOptionalFiniteNumber(rec.apparentTempMinC);
  const apparentTempMaxC = readOptionalFiniteNumber(rec.apparentTempMaxC);
  const windSpeedMaxKmh = readOptionalFiniteNumber(rec.windSpeedMaxKmh);
  const uvIndexMax = readOptionalFiniteNumber(rec.uvIndexMax);
  return {
    tempMinC,
    tempMaxC,
    precipitationProbability: precip,
    conditionCode: typeof rec.conditionCode === 'string' ? rec.conditionCode : '',
    conditionVi: typeof rec.conditionVi === 'string' ? rec.conditionVi : '',
    ...(apparentTempMinC !== null ? { apparentTempMinC } : {}),
    ...(apparentTempMaxC !== null ? { apparentTempMaxC } : {}),
    ...(windSpeedMaxKmh !== null ? { windSpeedMaxKmh } : {}),
    ...(uvIndexMax !== null ? { uvIndexMax } : {}),
  };
}

export function formatTempRange(weather: DailyWeather): string {
  return `${Math.round(weather.tempMinC)}–${Math.round(weather.tempMaxC)}°`;
}

export function formatWeatherExtras(weather: DailyWeather): string | null {
  const parts: string[] = [];
  if (
    weather.apparentTempMinC != null &&
    weather.apparentTempMaxC != null &&
    (Math.abs(weather.apparentTempMinC - weather.tempMinC) >= 2 ||
      Math.abs(weather.apparentTempMaxC - weather.tempMaxC) >= 2)
  ) {
    parts.push(
      `Cảm giác ${Math.round(weather.apparentTempMinC)}–${Math.round(weather.apparentTempMaxC)}°`,
    );
  }
  if (weather.windSpeedMaxKmh != null && weather.windSpeedMaxKmh >= 10) {
    parts.push(`Gió ${Math.round(weather.windSpeedMaxKmh)} km/h`);
  }
  if (weather.uvIndexMax != null && weather.uvIndexMax >= 3) {
    parts.push(`UV ${Math.round(weather.uvIndexMax)}`);
  }
  return parts.length > 0 ? parts.join(' · ') : null;
}

export function weeklyDayToFirestore(day: WeeklyDayPlan): Record<string, unknown> {
  return {
    date: day.date,
    occasion: day.occasion,
    note: day.note,
    itemIds: day.look.itemIds.slice(0, 10),
    explanation: day.look.explanation,
    styleBadges: day.look.styleBadges,
    weather: day.weather
      ? {
          tempMinC: day.weather.tempMinC,
          tempMaxC: day.weather.tempMaxC,
          precipitationProbability: day.weather.precipitationProbability,
          conditionCode: day.weather.conditionCode,
          conditionVi: day.weather.conditionVi,
          ...(day.weather.apparentTempMinC != null
            ? { apparentTempMinC: day.weather.apparentTempMinC }
            : {}),
          ...(day.weather.apparentTempMaxC != null
            ? { apparentTempMaxC: day.weather.apparentTempMaxC }
            : {}),
          ...(day.weather.windSpeedMaxKmh != null
            ? { windSpeedMaxKmh: day.weather.windSpeedMaxKmh }
            : {}),
          ...(day.weather.uvIndexMax != null ? { uvIndexMax: day.weather.uvIndexMax } : {}),
        }
      : null,
    hasAdjacentRepeat: day.hasAdjacentRepeat,
    isManuallyEdited: day.isManuallyEdited,
    skippedOutfits: day.skippedOutfits
      .slice(0, MAX_SKIPPED_OUTFITS)
      .map((ids) => ({ ids })),
    wornAt: day.wornAt,
  };
}

export function weeklyDayFromFirestore(raw: Record<string, unknown>): WeeklyDayPlan {
  const skippedOutfits: string[][] = [];
  if (Array.isArray(raw.skippedOutfits)) {
    for (const entry of raw.skippedOutfits) {
      if (entry && typeof entry === 'object' && 'ids' in entry) {
        const ids = readStringArray((entry as { ids: unknown }).ids);
        if (ids.length > 0) skippedOutfits.push(ids);
      }
    }
  }
  return {
    date: typeof raw.date === 'string' ? raw.date : '',
    occasion: typeof raw.occasion === 'string' ? raw.occasion : 'casual',
    note: typeof raw.note === 'string' && raw.note.trim() ? raw.note.trim() : null,
    look: {
      itemIds: readStringArray(raw.itemIds),
      explanation: typeof raw.explanation === 'string' ? raw.explanation.trim() : '',
      styleBadges: readStringArray(raw.styleBadges),
    },
    weather: parseDailyWeather(raw.weather),
    hasAdjacentRepeat: raw.hasAdjacentRepeat === true,
    isManuallyEdited: raw.isManuallyEdited === true,
    skippedOutfits,
    wornAt: typeof raw.wornAt === 'string' && raw.wornAt.trim() ? raw.wornAt : null,
  };
}

export function weeklyPlanToFirestore(
  plan: WeeklyPlan,
  now: Timestamp = Timestamp.now(),
): Record<string, unknown> {
  const days = plan.days.slice(0, 7).map(weeklyDayToFirestore);
  const cleanNotice =
    typeof plan.notice === 'string' && plan.notice.trim().length > 0
      ? plan.notice.trim().slice(0, MAX_PLAN_NOTICE_LENGTH)
      : null;

  return {
    days,
    notice: cleanNotice,
    createdAt: plan.createdAt || new Date().toISOString(),
    updatedAt: now,
  };
}

export function weeklyPlanFromFirestore(
  data: Record<string, unknown> | undefined | null,
): WeeklyPlan | null {
  if (!data || !Array.isArray(data.days)) return null;
  const days: WeeklyDayPlan[] = [];
  for (const entry of data.days) {
    if (entry && typeof entry === 'object') {
      days.push(weeklyDayFromFirestore(entry as Record<string, unknown>));
    }
  }
  if (days.length === 0) return null;
  return {
    days,
    notice:
      typeof data.notice === 'string' && data.notice.trim().length > 0
        ? data.notice.trim()
        : null,
    createdAt:
      typeof data.createdAt === 'string' && data.createdAt.trim().length > 0
        ? data.createdAt
        : new Date().toISOString(),
  };
}

export function findInitialDayIndex(plan: WeeklyPlan | null, now: Date = new Date()): number {
  if (!plan || plan.days.length === 0) return 0;
  const today = toDateKey(now);
  const idx = plan.days.findIndex((d) => d.date >= today);
  return idx === -1 ? 0 : idx;
}

const DISPLAY_CATEGORY_RANK: Record<string, number> = {
  dress: 0,
  outerwear: 1,
  top: 2,
  pants: 3,
  skirt: 4,
  shoes: 5,
  accessory: 6,
  unknown: 7,
};

export function sortOutfitGarments(
  ids: readonly string[],
  byId: ReadonlyMap<string, GarmentItem>,
): GarmentItem[] {
  const found: GarmentItem[] = [];
  for (const id of ids) {
    const item = byId.get(id);
    if (item) found.push(item);
  }
  return found.sort((a, b) => {
    const rankA = DISPLAY_CATEGORY_RANK[a.category] ?? 99;
    const rankB = DISPLAY_CATEGORY_RANK[b.category] ?? 99;
    return rankA - rankB;
  });
}

const MAIN_OUTFIT_CATEGORIES = new Set(['top', 'pants', 'skirt', 'dress', 'shoes']);

export function extractMainOutfitIds(
  ids: readonly string[],
  byId: ReadonlyMap<string, GarmentItem>,
): string[] | null {
  const main = distinctStrings(ids).filter((id) => {
    const cat = byId.get(id)?.category;
    return cat != null && MAIN_OUTFIT_CATEGORIES.has(cat);
  });
  if (main.length < 1 || main.length > 3) return null;
  const cats = new Set(main.map((id) => byId.get(id)!.category));
  const isDress =
    cats.has('dress') && (main.length === 1 || (main.length === 2 && cats.has('shoes')));
  const isSeparates =
    cats.has('top') &&
    (cats.has('pants') || cats.has('skirt')) &&
    (main.length === 2 || cats.has('shoes'));
  return isDress || isSeparates ? main : null;
}
