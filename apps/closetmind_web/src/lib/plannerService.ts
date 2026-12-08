import { apiRequestJson } from './apiClient';
import type { GarmentItem } from '../data/sampleGarments';
import {
  cityById,
  MAX_SKIPPED_OUTFITS,
  parseDailyWeather,
  pickBackendItems,
  styleMemoryToRequestJson,
  toBackendOutfitItem,
  toDateKey,
  type OutfitLook,
  type StyleMemory,
  type WeeklyDayPlan,
  type WeeklyPlan,
} from '../data/plannerModels';

export const PLANNER_AI_TIMEOUT_MS = 65_000;

interface BackendWeeklyDayOutfit {
  date?: string;
  occasion?: string;
  itemIds?: unknown;
  explanation?: string;
  styleBadges?: unknown;
  weather?: unknown;
  hasAdjacentRepeat?: boolean;
}

interface BackendWeeklyOutfitResponse {
  days?: BackendWeeklyDayOutfit[];
  status?: string;
  notice?: string | null;
}

interface BackendWeeklySwapDayResponse {
  day?: BackendWeeklyDayOutfit | null;
  status?: string;
  notice?: string | null;
}

function readStringArray(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  return raw
    .filter((entry): entry is string => typeof entry === 'string')
    .map((s) => s.trim())
    .filter((s) => s.length > 0);
}

function fromBackendDay(
  raw: BackendWeeklyDayOutfit,
  note: string | null,
): WeeklyDayPlan {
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

function buildLocationPayload(cityId: string) {
  const city = cityById(cityId);
  if (!city) return null;
  return {
    latitude: city.latitude,
    longitude: city.longitude,
  };
}

export async function generateWeeklyPlan(params: {
  items: readonly GarmentItem[];
  dayCount: number;
  occasion: string;
  note: string;
  dayOverrides?: readonly {
    occasion: string;
    note?: string;
    anchorItemIds?: readonly string[];
  }[];
  styleMemory: StyleMemory;
  now?: Date;
  signal?: AbortSignal;
}): Promise<{ days: WeeklyDayPlan[]; notice: string | null }> {
  const today = params.now ?? new Date();
  const cleanNote = params.note.trim().slice(0, 120);
  const pickedItems = pickBackendItems(params.items, params.styleMemory.avoidedItemIds);
  const validIds = new Set(pickedItems.map((i) => i.id));
  const nonUnknownIds = new Set(
    pickedItems.filter((i) => i.category !== 'unknown').map((i) => i.id),
  );

  const daysInput = Array.from({ length: Math.min(7, Math.max(3, params.dayCount)) }, (_, i) => {
    const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() + i);
    const override = params.dayOverrides?.[i];
    const dayOccasion = override?.occasion ?? params.occasion;
    const dayNote = (override?.note !== undefined ? override.note : cleanNote).trim().slice(0, 120);
    const anchors = Array.from(
      new Set((override?.anchorItemIds ?? []).filter((id) => nonUnknownIds.has(id))),
    ).slice(0, 2);
    return {
      date: toDateKey(d),
      occasion: dayOccasion,
      ...(dayNote ? { note: dayNote } : {}),
      ...(anchors.length > 0 ? { anchorItemIds: anchors } : {}),
    };
  });

  const notesByDate = new Map(
    daysInput.map((d) => [d.date, d.note ?? null] as const),
  );

  const response = await apiRequestJson<BackendWeeklyOutfitResponse>('/api/weekly-outfits', {
    method: 'POST',
    timeoutMs: PLANNER_AI_TIMEOUT_MS,
    signal: params.signal,
    body: {
      days: daysInput,
      location: buildLocationPayload(params.styleMemory.cityId),
      stylePreset: params.styleMemory.stylePreset,
      styleMemory: styleMemoryToRequestJson(params.styleMemory, validIds),
      items: pickedItems.map(toBackendOutfitItem),
    },
  });

  const days = Array.isArray(response.days)
    ? response.days.map((entry) =>
        fromBackendDay(entry, notesByDate.get(entry.date ?? '') ?? null),
      )
    : [];

  return {
    days,
    notice: typeof response.notice === 'string' && response.notice.trim() ? response.notice.trim() : null,
  };
}

export async function swapWeeklyDay(params: {
  items: readonly GarmentItem[];
  targetDay: WeeklyDayPlan;
  styleMemory: StyleMemory;
  previousDayItemIds?: readonly string[] | null;
  nextDayItemIds?: readonly string[] | null;
  signal?: AbortSignal;
}): Promise<{ day: WeeklyDayPlan | null; notice: string | null }> {
  const pickedItems = pickBackendItems(params.items, params.styleMemory.avoidedItemIds);
  const validIds = new Set(pickedItems.map((i) => i.id));

  const excludedOutfits = params.targetDay.skippedOutfits
    .filter((ids) => ids.length >= 2 && ids.length <= 6 && ids.every((id) => validIds.has(id)))
    .slice(-MAX_SKIPPED_OUTFITS);

  const cleanNote = params.targetDay.note?.trim().slice(0, 120) || null;

  const response = await apiRequestJson<BackendWeeklySwapDayResponse>(
    '/api/weekly-outfits/swap-day',
    {
      method: 'POST',
      timeoutMs: PLANNER_AI_TIMEOUT_MS,
      signal: params.signal,
      body: {
        targetDay: {
          date: params.targetDay.date,
          occasion: params.targetDay.occasion,
          ...(cleanNote ? { note: cleanNote } : {}),
        },
        location: buildLocationPayload(params.styleMemory.cityId),
        currentItemIds: params.targetDay.look.itemIds,
        excludedOutfits,
        ...(params.previousDayItemIds && params.previousDayItemIds.length > 0
          ? { previousDayItemIds: params.previousDayItemIds }
          : {}),
        ...(params.nextDayItemIds && params.nextDayItemIds.length > 0
          ? { nextDayItemIds: params.nextDayItemIds }
          : {}),
        stylePreset: params.styleMemory.stylePreset,
        styleMemory: styleMemoryToRequestJson(params.styleMemory, validIds),
        items: pickedItems.map(toBackendOutfitItem),
      },
    },
  );

  return {
    day: response.day ? fromBackendDay(response.day, cleanNote) : null,
    notice: typeof response.notice === 'string' && response.notice.trim() ? response.notice.trim() : null,
  };
}

const PREVIEW_PRESET_LOOKS: ReadonlyArray<{
  itemIds: readonly string[];
  explanation: string;
  styleBadges: readonly string[];
  weather: {
    tempMinC: number;
    tempMaxC: number;
    precipitationProbability: number | null;
    conditionCode: string;
    conditionVi: string;
  };
}> = [
  {
    itemIds: [
      'sample_top_cream_shirt',
      'sample_pants_black_trousers',
      'sample_shoes_white_sneakers',
    ],
    explanation:
      'Sơ mi be phom rộng phối quần tây đen ống suông tạo tỷ lệ thoáng nhẹ, đi cùng sneaker trắng để di chuyển cả ngày vẫn gọn gàng.',
    styleBadges: ['Tông trung tính', 'Cân bằng phom', 'Hợp trời nắng nhẹ'],
    weather: {
      tempMinC: 25,
      tempMaxC: 32,
      precipitationProbability: 15,
      conditionCode: 'partly_cloudy',
      conditionVi: 'Nắng nhẹ, có mây',
    },
  },
  {
    itemIds: [
      'sample_dress_olive_midi',
      'sample_outer_beige_trench',
      'sample_shoes_white_sneakers',
    ],
    explanation:
      'Váy liền xanh rêu dịu mắt kết hợp trench coat màu be giúp giữ ấm khi trời có gió nhẹ và chuyển mưa rào cuối chiều.',
    styleBadges: ['Màu hài hòa', 'Có lớp khoác', 'Phòng mưa chiều'],
    weather: {
      tempMinC: 23,
      tempMaxC: 29,
      precipitationProbability: 55,
      conditionCode: 'rain',
      conditionVi: 'Có mưa rào nhẹ',
    },
  },
  {
    itemIds: [
      'sample_top_navy_polo',
      'sample_pants_beige_chinos',
      'sample_shoes_white_sneakers',
    ],
    explanation:
      'Áo polo xanh navy dệt kim đi với quần kaki be sáng mang lại vẻ chỉnh tề vừa đủ cho ngày làm việc linh hoạt.',
    styleBadges: ['Thanh lịch', 'Tương phản dịu', 'Thoáng mát'],
    weather: {
      tempMinC: 26,
      tempMaxC: 33,
      precipitationProbability: 10,
      conditionCode: 'clear',
      conditionVi: 'Trời nắng ráo',
    },
  },
  {
    itemIds: [
      'sample_top_striped_knit',
      'sample_skirt_brown_midi',
      'sample_shoes_white_sneakers',
    ],
    explanation:
      'Áo len mỏng kẻ sọc làm điểm nhấn duy nhất kết hợp chân váy midi nâu trơn để tổng thể nhẹ nhàng không rối mắt.',
    styleBadges: ['1 món họa tiết', 'Hàn Quốc nhẹ nhàng'],
    weather: {
      tempMinC: 24,
      tempMaxC: 30,
      precipitationProbability: 25,
      conditionCode: 'cloudy',
      conditionVi: 'Nhiều mây, dịu mát',
    },
  },
  {
    itemIds: [
      'sample_top_white_tee',
      'sample_outer_charcoal_blazer',
      'sample_pants_black_trousers',
      'sample_shoes_white_sneakers',
    ],
    explanation:
      'Layer áo thun trắng trong blazer xám than giữ nét gọn gàng khi họp hành mà vẫn thoải mái khi tháo khoác ngoài.',
    styleBadges: ['Layer gọn gàng', 'Tối giản'],
    weather: {
      tempMinC: 25,
      tempMaxC: 31,
      precipitationProbability: 20,
      conditionCode: 'partly_cloudy',
      conditionVi: 'Nắng ấm ban trưa',
    },
  },
  {
    itemIds: [
      'sample_top_white_tee',
      'sample_skirt_black_mini',
      'sample_shoes_white_sneakers',
    ],
    explanation:
      'Cặp đen trắng cổ điển cùng chân váy chữ A tạo cảm giác năng động và dễ phối nhanh cho cuối tuần.',
    styleBadges: ['Tối giản đen trắng', 'Năng động'],
    weather: {
      tempMinC: 26,
      tempMaxC: 34,
      precipitationProbability: 10,
      conditionCode: 'clear',
      conditionVi: 'Nắng đẹp',
    },
  },
  {
    itemIds: [
      'sample_dress_black_slip',
      'sample_outer_beige_trench',
      'sample_shoes_white_sneakers',
    ],
    explanation:
      'Váy suông đen tối giản khoác ngoài trench coat be giúp giữ phom thanh lịch cho buổi hẹn cuối tuần.',
    styleBadges: ['Cổ điển tinh tế', 'Dễ di chuyển'],
    weather: {
      tempMinC: 24,
      tempMaxC: 30,
      precipitationProbability: 30,
      conditionCode: 'cloudy',
      conditionVi: 'Mát mẻ cuối ngày',
    },
  },
];

export function buildPreviewWeeklyPlan(
  items: readonly GarmentItem[],
  opts?: { dayCount?: number; occasion?: string; now?: Date },
): WeeklyPlan {
  const today = opts?.now ?? new Date();
  const dayCount = Math.min(7, Math.max(3, opts?.dayCount ?? 7));
  const occasion = opts?.occasion ?? 'work';
  const validIds = new Set(items.map((i) => i.id));

  const days: WeeklyDayPlan[] = Array.from({ length: dayCount }, (_, i) => {
    const preset = PREVIEW_PRESET_LOOKS[i % PREVIEW_PRESET_LOOKS.length];
    const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() + i);
    const filteredIds = preset.itemIds.filter((id) => validIds.has(id));
    return {
      date: toDateKey(d),
      occasion,
      note: null,
      look: {
        itemIds: filteredIds.length >= 2 ? filteredIds : items.slice(0, 3).map((x) => x.id),
        explanation: preset.explanation,
        styleBadges: [...preset.styleBadges],
      },
      weather: { ...preset.weather },
      hasAdjacentRepeat: false,
      isManuallyEdited: false,
      skippedOutfits: [],
      wornAt: null,
    };
  });

  return {
    days,
    notice: null,
    createdAt: today.toISOString(),
  };
}

export function buildPreviewSwapOutfit(
  targetDay: WeeklyDayPlan,
  items: readonly GarmentItem[],
): WeeklyDayPlan | null {
  const validIds = new Set(items.map((i) => i.id));
  const currentKey = [...targetDay.look.itemIds].sort().join('|');
  for (const preset of PREVIEW_PRESET_LOOKS) {
    const candidateIds = preset.itemIds.filter((id) => validIds.has(id));
    if (candidateIds.length < 2) continue;
    const candidateKey = [...candidateIds].sort().join('|');
    if (candidateKey === currentKey) continue;
    const isSkipped = targetDay.skippedOutfits.some(
      (skipped) => [...skipped].sort().join('|') === candidateKey,
    );
    if (isSkipped) continue;
    return {
      ...targetDay,
      look: {
        itemIds: candidateIds,
        explanation: preset.explanation,
        styleBadges: [...preset.styleBadges],
      },
      isManuallyEdited: false,
      hasAdjacentRepeat: false,
      wornAt: null,
    };
  }
  return null;
}

export interface PreferenceAnalysis {
  status: string;
  conditions: string[];
  softPreferences: string;
  issues: string[];
  confirmationToken: string | null;
  needsClarification: boolean;
}

interface BackendPreferenceResponse {
  status?: string;
  conditions?: unknown;
  softPreferences?: string;
  issues?: unknown;
  confirmationToken?: string | null;
}

interface BackendQuickOutfitEntry {
  itemIds?: unknown;
  explanation?: string;
  styleBadges?: unknown;
}

interface BackendQuickSuggestResponse {
  outfits?: BackendQuickOutfitEntry[];
  status?: string;
  notice?: string | null;
}

function buildQuickBody(params: {
  items: readonly GarmentItem[];
  occasion: string;
  preferences: string;
  confirmationToken?: string | null;
  anchorItemIds?: readonly string[];
  excludedOutfits?: readonly (readonly string[])[];
  styleMemory: StyleMemory;
}) {
  const pickedItems = pickBackendItems(params.items, params.styleMemory.avoidedItemIds);
  const validIds = new Set(pickedItems.map((i) => i.id));
  const nonUnknownIds = new Set(
    pickedItems.filter((i) => i.category !== 'unknown').map((i) => i.id),
  );
  const anchors = Array.from(
    new Set((params.anchorItemIds ?? []).filter((id) => nonUnknownIds.has(id))),
  ).slice(0, 2);
  const cleanPrefs = params.preferences.trim().slice(0, 500);
  const location = buildLocationPayload(params.styleMemory.cityId);

  return {
    occasion: params.occasion,
    ...(cleanPrefs ? { preferences: cleanPrefs } : {}),
    ...(params.confirmationToken ? { confirmationToken: params.confirmationToken } : {}),
    ...(location ? { location } : {}),
    ...(anchors.length > 0 ? { anchorItemIds: anchors } : {}),
    excludedOutfits: (params.excludedOutfits ?? []).slice(-30),
    stylePreset: params.styleMemory.stylePreset,
    styleMemory: styleMemoryToRequestJson(params.styleMemory, validIds),
    items: pickedItems.map(toBackendOutfitItem),
  };
}

export async function analyzeQuickPreferences(params: {
  items: readonly GarmentItem[];
  occasion: string;
  preferences: string;
  anchorItemIds?: readonly string[];
  styleMemory: StyleMemory;
  signal?: AbortSignal;
}): Promise<PreferenceAnalysis> {
  const response = await apiRequestJson<BackendPreferenceResponse>(
    '/api/outfit-suggestions/preferences',
    {
      method: 'POST',
      timeoutMs: PLANNER_AI_TIMEOUT_MS,
      signal: params.signal,
      body: buildQuickBody(params),
    },
  );
  const status = typeof response.status === 'string' ? response.status : '';
  const token =
    typeof response.confirmationToken === 'string' && response.confirmationToken.trim()
      ? response.confirmationToken
      : null;
  return {
    status,
    conditions: readStringArray(response.conditions),
    softPreferences:
      typeof response.softPreferences === 'string' ? response.softPreferences.trim() : '',
    issues: readStringArray(response.issues),
    confirmationToken: token,
    needsClarification: status === 'needs_clarification' || token === null,
  };
}

export async function suggestQuickOutfits(params: {
  items: readonly GarmentItem[];
  occasion: string;
  preferences: string;
  confirmationToken?: string | null;
  anchorItemIds?: readonly string[];
  excludedOutfits?: readonly (readonly string[])[];
  styleMemory: StyleMemory;
  signal?: AbortSignal;
}): Promise<{ outfits: OutfitLook[]; notice: string | null }> {
  const response = await apiRequestJson<BackendQuickSuggestResponse>(
    '/api/outfit-suggestions',
    {
      method: 'POST',
      timeoutMs: PLANNER_AI_TIMEOUT_MS,
      signal: params.signal,
      body: buildQuickBody(params),
    },
  );
  const pickedIds = new Set(params.items.map((i) => i.id));
  const outfits: OutfitLook[] = [];
  if (Array.isArray(response.outfits)) {
    for (const entry of response.outfits) {
      const itemIds = readStringArray(entry.itemIds).filter((id) => pickedIds.has(id));
      if (itemIds.length < 2) continue;
      outfits.push({
        itemIds,
        explanation: typeof entry.explanation === 'string' ? entry.explanation.trim() : '',
        styleBadges: readStringArray(entry.styleBadges),
      });
    }
  }
  return {
    outfits,
    notice:
      typeof response.notice === 'string' && response.notice.trim()
        ? response.notice.trim()
        : null,
  };
}

export function buildPreviewQuickOutfits(
  items: readonly GarmentItem[],
  anchorItemIds: readonly string[] = [],
): OutfitLook[] {
  const validIds = new Set(items.map((i) => i.id));
  const looks: OutfitLook[] = [];
  for (const preset of PREVIEW_PRESET_LOOKS) {
    const ids = preset.itemIds.filter((id) => validIds.has(id));
    if (ids.length < 2) continue;
    if (anchorItemIds.length > 0 && !anchorItemIds.every((id) => ids.includes(id))) {
      continue;
    }
    looks.push({
      itemIds: ids,
      explanation: preset.explanation,
      styleBadges: [...preset.styleBadges],
    });
    if (looks.length >= 3) break;
  }
  if (looks.length === 0 && items.length >= 2) {
    looks.push({
      itemIds: items.slice(0, 3).map((x) => x.id),
      explanation: 'Bộ phối nhanh từ những món có sẵn trong tủ của bạn.',
      styleBadges: ['Phối nhanh', 'Gọn gàng'],
    });
  }
  return looks;
}
