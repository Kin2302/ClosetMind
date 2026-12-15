import { Timestamp } from 'firebase/firestore';
import { describe, expect, it } from 'vitest';
import { buildSampleGarments } from '../sampleGarments';
import {
  ALLOWED_STYLE_MEMORY_KEYS,
  ALLOWED_WEEKLY_PLAN_KEYS,
  canMakeOutfit,
  canRemoveGarmentFromOutfit,
  cityLabel,
  createDefaultStyleMemory,
  extractMainOutfitIds,
  formatWeatherExtras,
  isValidOutfitIds,
  MAX_AVOIDED_ITEMS,
  MAX_BACKEND_ITEMS,
  MAX_LIKED_OUTFITS,
  MAX_PREFERRED_COLORS,
  parseDailyWeather,
  pickBackendItems,
  PLANNER_CITIES,
  PLANNER_OCCASIONS,
  presetLabel,
  sanitizeStyleMemory,
  STYLE_PRESET_ORDER,
  styleMemoryFromFirestore,
  styleMemoryToFirestore,
  toBackendOutfitItem,
  weeklyPlanFromFirestore,
  weeklyPlanToFirestore,
  type WeeklyPlan,
} from '../plannerModels';
import { buildPreviewWeeklyPlan } from '../../lib/plannerService';

describe('ClosetMind Web Weekly Planner & Style Memory Models', () => {
  it('includes all 8 Vietnam cities and 6 Fashion Playbook presets', () => {
    expect(PLANNER_CITIES).toHaveLength(8);
    expect(STYLE_PRESET_ORDER).toHaveLength(6);
    expect(cityLabel('hcm')).toBe('TP. Hồ Chí Minh');
    expect(cityLabel('none')).toBe('Không dùng thời tiết');
    expect(presetLabel('old_money')).toBe('Cổ điển tinh tế');
  });

  it('serializes styleMemory strictly within firestore.rules 8 keys and limits', () => {
    const allowedKeys = new Set<string>(ALLOWED_STYLE_MEMORY_KEYS);
    const tooManyLiked = Array.from({ length: 14 }, (_, i) => [
      `top_${i}`,
      `pants_${i}`,
    ]);
    const tooManyColors = ['black', 'white', 'beige', 'brown', 'blue', 'green', 'invalid'];
    const tooManyAvoided = Array.from({ length: 25 }, (_, i) => `item_${i}`);

    const raw = {
      ...createDefaultStyleMemory(),
      stylePreset: 'minimalist' as const,
      cityId: 'hanoi',
      genderPreference: 'men' as const,
      likedOutfits: [...tooManyLiked, ['single_only']],
      preferredColors: tooManyColors,
      preferredStyleTags: ['tối giản', 'thanh lịch'],
      avoidedItemIds: tooManyAvoided,
    };

    const payload = styleMemoryToFirestore(raw);
    const keys = Object.keys(payload);
    expect(keys).toHaveLength(8);
    for (const key of keys) {
      expect(allowedKeys.has(key)).toBe(true);
    }
    expect(payload.updatedAt).toBeInstanceOf(Timestamp);
    expect(payload.genderPreference).toBe('men');
    expect(payload.likedOutfits).toHaveLength(MAX_LIKED_OUTFITS);
    expect((payload.likedOutfits as Array<{ ids: string[] }>)[0]).toHaveProperty('ids');
    expect(payload.preferredColors).toHaveLength(MAX_PREFERRED_COLORS);
    expect(payload.preferredColors).not.toContain('invalid');
    expect(payload.avoidedItemIds).toHaveLength(MAX_AVOIDED_ITEMS);

    const parsed = styleMemoryFromFirestore(payload);
    expect(parsed.stylePreset).toBe('minimalist');
    expect(parsed.cityId).toBe('hanoi');
    expect(parsed.genderPreference).toBe('men');
    expect(parsed.likedOutfits).toHaveLength(MAX_LIKED_OUTFITS);
    expect(parsed.preferredColors).toEqual(['black', 'white', 'beige', 'brown', 'blue']);
  });

  it('sanitizes stale item IDs out of styleMemory when wardrobe IDs are provided', () => {
    const valid = new Set(['g1', 'g2', 'g3']);
    const clean = sanitizeStyleMemory(
      {
        stylePreset: 'korean_soft',
        cityId: 'dalat',
        genderPreference: 'women',
        likedOutfits: [
          ['g1', 'g2'],
          ['g1', 'deleted_item'],
        ],
        preferredColors: ['beige'],
        preferredStyleTags: [],
        avoidedItemIds: ['g3', 'deleted_item'],
      },
      valid,
    );
    expect(clean.likedOutfits).toEqual([['g1', 'g2']]);
    expect(clean.avoidedItemIds).toEqual(['g3']);
  });

  it('serializes weeklyPlans/current within firestore.rules 4 keys and round-trips cleanly', () => {
    const allowedKeys = new Set<string>(ALLOWED_WEEKLY_PLAN_KEYS);
    const samples = buildSampleGarments(new Date('2026-12-06T00:00:00.000Z'));
    const plan: WeeklyPlan = {
      ...buildPreviewWeeklyPlan(samples, { dayCount: 5, occasion: 'work' }),
      notice: 'a'.repeat(650),
    };

    const payload = weeklyPlanToFirestore(plan);
    const keys = Object.keys(payload);
    expect(keys).toHaveLength(4);
    for (const key of keys) {
      expect(allowedKeys.has(key)).toBe(true);
    }
    expect(payload.updatedAt).toBeInstanceOf(Timestamp);
    expect((payload.notice as string).length).toBe(500);
    expect((payload.days as unknown[]).length).toBe(5);

    const roundTrip = weeklyPlanFromFirestore(payload);
    expect(roundTrip).not.toBeNull();
    expect(roundTrip!.days).toHaveLength(5);
    expect(roundTrip!.days[0].look.itemIds.length).toBeGreaterThanOrEqual(2);
  });

  it('validates outfit rules for top+bottom, dress+shoes, and safe garment removal', () => {
    const samples = buildSampleGarments(new Date('2026-12-06T00:00:00.000Z'));
    const byId = new Map(samples.map((s) => [s.id, s]));

    expect(canMakeOutfit(samples)).toBe(true);
    expect(canMakeOutfit(samples.filter((s) => s.category === 'top'))).toBe(false);

    expect(
      isValidOutfitIds(
        ['sample_top_cream_shirt', 'sample_pants_black_trousers', 'sample_outer_beige_trench'],
        byId,
      ),
    ).toBe(true);
    expect(
      isValidOutfitIds(['sample_dress_olive_midi'], byId),
    ).toBe(true);
    expect(
      isValidOutfitIds(['sample_dress_olive_midi', 'sample_shoes_white_sneakers'], byId),
    ).toBe(true);
    expect(
      isValidOutfitIds(['sample_top_cream_shirt', 'sample_shoes_white_sneakers'], byId),
    ).toBe(false);

    expect(
      canRemoveGarmentFromOutfit(
        ['sample_top_cream_shirt', 'sample_pants_black_trousers', 'sample_outer_beige_trench'],
        'sample_outer_beige_trench',
        byId,
      ),
    ).toBe(true);
    expect(
      canRemoveGarmentFromOutfit(
        ['sample_top_cream_shirt', 'sample_pants_black_trousers', 'sample_outer_beige_trench'],
        'sample_pants_black_trousers',
        byId,
      ),
    ).toBe(false);
  });

  it('serializes Backend OutfitItem with itemId and caps items at 200', () => {
    const base = buildSampleGarments(new Date('2026-12-06T00:00:00.000Z'))[0];
    const dto = toBackendOutfitItem(base);
    expect(dto.itemId).toBe(base.id);
    expect('id' in dto).toBe(false);
    expect(dto.isFavorite).toBe(base.isFavorite);
    expect(dto.wearCount).toBe(base.wearCount);

    expect(PLANNER_OCCASIONS).toHaveLength(7);

    const weather = parseDailyWeather({
      tempMinC: 25,
      tempMaxC: 33,
      precipitationProbability: 20,
      conditionCode: 'clear',
      conditionVi: 'Nắng nóng',
      apparentTempMinC: 27,
      apparentTempMaxC: 36,
      windSpeedMaxKmh: 16,
      uvIndexMax: 9,
    });
    expect(weather).not.toBeNull();
    expect(formatWeatherExtras(weather!)).toBe('Cảm giác 27–36° · Gió 16 km/h · UV 9');

    const byId = new Map(
      buildSampleGarments(new Date('2026-12-06T00:00:00.000Z')).map((s) => [s.id, s]),
    );
    expect(
      extractMainOutfitIds(
        ['sample_top_cream_shirt', 'sample_pants_black_trousers', 'sample_outer_beige_trench'],
        byId,
      ),
    ).toEqual(['sample_top_cream_shirt', 'sample_pants_black_trousers']);

    const many = Array.from({ length: 220 }, (_, i) => ({
      ...base,
      id: `g_${i}`,
      updatedAt: new Date(2026, 0, 1, 0, i),
    }));
    const picked = pickBackendItems(many, ['g_219']);
    expect(picked).toHaveLength(MAX_BACKEND_ITEMS);
    expect(picked.some((g) => g.id === 'g_219')).toBe(false);

    // Single-item dress in extractMainOutfitIds & hidden fields on toBackendOutfitItem
    expect(extractMainOutfitIds(['sample_dress_olive_midi'], byId)).toEqual([
      'sample_dress_olive_midi',
    ]);
    const richDto = toBackendOutfitItem({
      ...base,
      colors: ['white', 'black', 'beige', 'blue', 'gray', 'red'],
      enLabel: 'white cotton shirt',
      lifeTags: ['womenswear', 'invalid_tag'],
      embeddingInt8Base64: 'AQID',
      scale: 0.0028,
      embeddingModelVersion: 'v1',
    });
    expect(richDto.colors).toHaveLength(5);
    expect(richDto.enLabel).toBe('white cotton shirt');
    expect(richDto.lifeTags).toEqual(['womenswear']);
    expect(richDto.embeddingInt8Base64).toBe('AQID');
    expect(richDto.scale).toBe(0.0028);
    expect('embeddingModelVersion' in richDto).toBe(false);
  });
});
