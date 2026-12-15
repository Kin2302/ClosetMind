import { describe, expect, it } from 'vitest';
import { buildSampleGarments, type GarmentItem } from '../sampleGarments';
import {
  applyTryOnSlotSelection,
  buildTryOnCacheKey,
  extractTryOnRouteStateIds,
  isTryOnClothingSupported,
  mapBasicTryOnCategory,
  mapOutfitTryOnCategory,
  resolveTryOnHandoff,
  upsertTryOnHistory,
  type TryOnHistoryEntry,
} from '../tryOnModels';

function makeGarment(id: string, category: string): GarmentItem {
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
    localAssetPath: `assets/sample_garments/${id}.jpg`,
    isFavorite: false,
    isSample: true,
    wearCount: 0,
    lastWornAt: null,
    price: null,
    createdAt: new Date('2026-12-01T00:00:00Z'),
    updatedAt: new Date('2026-12-01T00:00:00Z'),
  };
}

function makeHistoryEntry(idx: number, cacheKey = `key-${idx}`): TryOnHistoryEntry {
  return {
    id: `entry-${idx}`,
    cacheKey,
    personLabel: 'Người mẫu nữ',
    personMode: 'model',
    modelId: 'female',
    garmentIds: [`g-${idx}`],
    garmentNames: [`Món ${idx}`],
    beforeUrl: '/assets/tryon_models/model_female.jpg',
    resultUrl: `blob:http://localhost/result-${idx}`,
    beforeIsBlob: false,
    resultIsBlob: true,
    createdAt: 1000 + idx,
  };
}

describe('tryOnModels', () => {
  it('accepts 5 clothing categories and rejects shoes, accessory, and unknown', () => {
    for (const cat of ['top', 'pants', 'skirt', 'dress', 'outerwear']) {
      expect(isTryOnClothingSupported({ category: cat })).toBe(true);
    }
    expect(isTryOnClothingSupported({ category: 'shoes' })).toBe(false);
    expect(isTryOnClothingSupported({ category: 'accessory' })).toBe(false);
    expect(isTryOnClothingSupported({ category: 'unknown' })).toBe(false);
  });

  it('maps basic try-on categories vs outfit try-on categories properly', () => {
    expect(mapBasicTryOnCategory('top')).toBe('tops');
    expect(mapBasicTryOnCategory('pants')).toBe('bottoms');
    expect(mapBasicTryOnCategory('skirt')).toBe('bottoms');
    expect(mapBasicTryOnCategory('dress')).toBe('one-pieces');
    expect(mapBasicTryOnCategory('outerwear')).toBeNull();

    expect(mapOutfitTryOnCategory('outerwear')).toBe('outerwear');
    expect(mapOutfitTryOnCategory('shoes')).toBeNull();
  });

  it('toggles off an already selected garment', () => {
    const top = makeGarment('t1', 'top');
    const pants = makeGarment('p1', 'pants');
    const result = applyTryOnSlotSelection([top, pants], top);
    expect(result.map((g) => g.id)).toEqual(['p1']);
  });

  it('replaces conflicting top or bottom slots cleanly', () => {
    const top1 = makeGarment('t1', 'top');
    const top2 = makeGarment('t2', 'top');
    const pants = makeGarment('p1', 'pants');
    const skirt = makeGarment('s1', 'skirt');

    const withNewTop = applyTryOnSlotSelection([top1, pants], top2);
    expect(withNewTop.map((g) => g.id)).toEqual(['p1', 't2']);

    const withSkirt = applyTryOnSlotSelection(withNewTop, skirt);
    expect(withSkirt.map((g) => g.id)).toEqual(['t2', 's1']);
  });

  it('enforces dress exclusivity while preserving outerwear', () => {
    const top = makeGarment('t1', 'top');
    const pants = makeGarment('p1', 'pants');
    const outer = makeGarment('o1', 'outerwear');
    const dress = makeGarment('d1', 'dress');

    const withDress = applyTryOnSlotSelection([top, pants, outer], dress);
    expect(withDress.map((g) => g.id)).toEqual(['o1', 'd1']);

    const backToTop = applyTryOnSlotSelection(withDress, top);
    expect(backToTop.map((g) => g.id)).toEqual(['o1', 't1']);
  });

  it('resolves handoff from weekly planner, keeping clothing and counting skipped shoes/accessory', () => {
    const samples = buildSampleGarments();
    const top = samples.find((g) => g.category === 'top')!;
    const pants = samples.find((g) => g.category === 'pants')!;
    const shoes = samples.find((g) => g.category === 'shoes')!;

    const resolved = resolveTryOnHandoff([top.id, pants.id, shoes.id, 'missing_id'], samples);
    expect(resolved.selected.map((g) => g.id)).toEqual([top.id, pants.id]);
    expect(resolved.skippedUnsupportedCount).toBe(1);
    expect(resolved.missingCount).toBe(1);
  });

  it('builds order-independent cache keys sensitive to person key', () => {
    const top = makeGarment('t1', 'top');
    const pants = makeGarment('p1', 'pants');

    const keyA = buildTryOnCacheKey('model:female', [top, pants]);
    const keyB = buildTryOnCacheKey('model:female', [pants, top]);
    const keyMale = buildTryOnCacheKey('model:male', [top, pants]);

    expect(keyA).toBe(keyB);
    expect(keyA).not.toBe(keyMale);
  });

  it('caps session history at 6 entries and returns evicted entries for blob cleanup', () => {
    let entries: TryOnHistoryEntry[] = [];
    for (let i = 1; i <= 6; i++) {
      const res = upsertTryOnHistory(entries, makeHistoryEntry(i), 6);
      entries = res.entries;
      expect(res.evicted).toHaveLength(0);
    }
    expect(entries).toHaveLength(6);

    const seventh = makeHistoryEntry(7);
    const overflow = upsertTryOnHistory(entries, seventh, 6);
    expect(overflow.entries).toHaveLength(6);
    expect(overflow.entries[0].id).toBe('entry-7');
    expect(overflow.evicted.map((e) => e.id)).toEqual(['entry-1']);
  });

  it('extracts valid item IDs from router navigation state and ignores invalid states', () => {
    expect(extractTryOnRouteStateIds({ tryOnItemIds: ['a1', 'q1', '', '  '] })).toEqual([
      'a1',
      'q1',
    ]);
    expect(extractTryOnRouteStateIds({ tryOnItemIds: [] })).toBeNull();
    expect(extractTryOnRouteStateIds({ tryOnItemIds: [''] })).toBeNull();
    expect(extractTryOnRouteStateIds({})).toBeNull();
    expect(extractTryOnRouteStateIds(null)).toBeNull();
    expect(extractTryOnRouteStateIds(undefined)).toBeNull();
  });
});
