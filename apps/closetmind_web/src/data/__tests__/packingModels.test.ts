import { Timestamp } from 'firebase/firestore';
import { describe, expect, it } from 'vitest';
import type { GarmentItem } from '../sampleGarments';
import {
  packingPlanFromFirestore,
  packingPlanToFirestore,
  recomputePackingStats,
  TRAVEL_OCCASIONS,
  TRAVEL_OCCASION_LABELS,
  travelOccasionLabel,
  type TravelPackingPlan,
} from '../packingModels';

function makeGarment(id: string, category: GarmentItem['category']): GarmentItem {
  return {
    id,
    name: `Món ${id}`,
    category,
    subcategory: null,
    colors: ['black'],
    pattern: 'solid',
    fit: 'regular',
    formality: 'casual',
    weatherWeight: 'medium',
    details: [],
    styleTags: [],
    occasions: ['casual'],
    imageUrl: null,
    imagePublicId: null,
    localAssetPath: null,
    isFavorite: false,
    isSample: false,
    wearCount: 0,
    lastWornAt: null,
    price: null,
    createdAt: new Date('2026-12-01T00:00:00Z'),
    updatedAt: new Date('2026-12-01T00:00:00Z'),
  };
}

describe('Travel Packing Models & Firestore Schema Compliance', () => {
  it('round-trips TravelPackingPlan with exact 22 allowed keys and HTTPS-only sources', () => {
    const plan: TravelPackingPlan = {
      destination: 'Đà Lạt',
      country: 'Việt Nam',
      latitude: 11.9404,
      longitude: 108.4583,
      vibeSummary: 'Se lạnh dịu nhẹ, hợp phối lớp tông trung tính.',
      dressEtiquette: 'Mang áo khoác mỏng buổi tối.',
      usedLiveSearch: true,
      sources: [
        { title: 'Cẩm nang 1', url: 'https://travel.example.vn/1' },
        { title: 'Không an toàn', url: 'http://bad.example.com/2' },
      ],
      concepts: ['Cà phê gỗ Vintage', 'Tối giản'],
      userNeeds: 'Đi 3 ngày có chụp ảnh',
      days: [
        {
          date: '2026-12-10',
          occasion: 'casual',
          note: 'Dạo hồ',
          look: {
            itemIds: ['a1', 'q1', 'g1'],
            explanation: 'Áo trắng phối quần đen và giày trắng.',
            styleBadges: ['Tối giản'],
          },
          weather: {
            tempMinC: 14,
            tempMaxC: 22,
            precipitationProbability: 20,
            conditionCode: 'cloudy',
            conditionVi: 'Nhiều mây',
          },
          hasAdjacentRepeat: false,
          isManuallyEdited: false,
          skippedOutfits: [],
          wornAt: null,
        },
      ],
      packedItemIds: ['a1', 'q1', 'g1'],
      checkedItemIds: ['a1', 'missing_item'],
      totalOutfitSlots: 3,
      savedItemCount: 0,
      packingTips: ['Mang áo khoác mỏng'],
      agentSteps: [
        {
          toolName: 'search_destination_context',
          titleVi: 'Tra cứu địa danh & bối cảnh',
          summaryVi: 'Đã tìm bối cảnh Đà Lạt.',
          status: 'ok',
          latencyMs: 250,
        },
      ],
      packingMode: 'minimal',
      travelProfile: {
        climateNuance: 'Se lạnh sáng tối',
        terrainAndFootwear: 'Nhiều dốc, đi sneaker',
        culturalDressCode: 'Kín đáo khi vào thiền viện',
        photoPalette: ['Kem', 'Nâu'],
        essentialHints: ['Áo gió mỏng'],
      },
      notice: null,
      createdAt: '2026-12-08T10:00:00Z',
    };

    const payload = packingPlanToFirestore(plan, Timestamp.fromMillis(1700000000000));
    expect(Object.keys(payload).sort()).toEqual([
      'agentSteps',
      'checkedItemIds',
      'concepts',
      'country',
      'createdAt',
      'days',
      'destination',
      'dressEtiquette',
      'latitude',
      'longitude',
      'notice',
      'packedItemIds',
      'packingMode',
      'packingTips',
      'savedItemCount',
      'sources',
      'totalOutfitSlots',
      'travelProfile',
      'updatedAt',
      'usedLiveSearch',
      'userNeeds',
      'vibeSummary',
    ]);
    expect(payload.sources).toEqual([
      { title: 'Cẩm nang 1', url: 'https://travel.example.vn/1' },
    ]);
    expect(payload.checkedItemIds).toEqual(['a1']);
    expect(payload.packingMode).toBe('minimal');

    const restored = packingPlanFromFirestore(payload);
    expect(restored).not.toBeNull();
    expect(restored?.destination).toBe('Đà Lạt');
    expect(restored?.sources).toHaveLength(1);
    expect(restored?.checkedItemIds).toEqual(['a1']);
    expect(restored?.agentSteps[0].toolName).toBe('search_destination_context');
    expect(restored?.packingMode).toBe('minimal');
    expect(restored?.travelProfile?.photoPalette).toEqual(['Kem', 'Nâu']);
  });

  it('recomputes packed items, savedItemCount, wear days, and prunes removed checked items', () => {
    const itemsById = new Map<string, GarmentItem>([
      ['c1', makeGarment('c1', 'outerwear')],
      ['a1', makeGarment('a1', 'top')],
      ['a2', makeGarment('a2', 'top')],
      ['q1', makeGarment('q1', 'pants')],
      ['g1', makeGarment('g1', 'shoes')],
    ]);

    const days = [
      {
        date: '2026-12-10',
        occasion: 'casual',
        note: null,
        look: { itemIds: ['a1', 'q1', 'g1', 'c1'], explanation: '', styleBadges: [] },
        weather: null,
        hasAdjacentRepeat: false,
        isManuallyEdited: false,
        skippedOutfits: [],
        wornAt: null,
      },
      {
        date: '2026-12-11',
        occasion: 'casual',
        note: null,
        look: { itemIds: ['a2', 'q1', 'g1', 'c1'], explanation: '', styleBadges: [] },
        weather: null,
        hasAdjacentRepeat: false,
        isManuallyEdited: false,
        skippedOutfits: [],
        wornAt: null,
      },
    ];

    const stats = recomputePackingStats(days, ['q1', 'removed_id'], itemsById);
    expect(stats.packedItemIds).toEqual(['c1', 'a1', 'a2', 'q1', 'g1']);
    expect(stats.totalOutfitSlots).toBe(8);
    expect(stats.savedItemCount).toBe(3);
    expect(stats.checkedItemIds).toEqual(['q1']);
    expect(stats.wearDaysById.get('q1')).toBe(2);
    expect(stats.wearDaysById.get('a1')).toBe(1);
  });

  it('exposes 6 travel-only occasions without study and maps labels safely', () => {
    expect(TRAVEL_OCCASIONS).toHaveLength(6);
    expect(TRAVEL_OCCASIONS as readonly string[]).not.toContain('study');
    for (const key of TRAVEL_OCCASIONS) {
      expect(travelOccasionLabel(key)).toBe(TRAVEL_OCCASION_LABELS[key]);
    }
    expect(travelOccasionLabel('study')).toBe('Dạo chơi');
    expect(travelOccasionLabel('unknown_key')).toBe('Dạo chơi');
  });
});
