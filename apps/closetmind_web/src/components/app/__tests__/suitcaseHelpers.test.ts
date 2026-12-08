import { describe, expect, it } from 'vitest';
import { buildSampleGarments, type GarmentItem } from '../../../data/sampleGarments';
import { COLOR_SWATCHES } from '../../../data/wardrobeCatalog';
import {
  buildFoldedSuitcaseItems,
  computeSuitcaseVisualMetrics,
  deriveFabricAccentHex,
  formatDestinationStampCode,
  resolveGarmentFabricColor,
} from '../suitcaseHelpers';

describe('suitcaseHelpers', () => {
  it('resolves known garment colors, Vietnamese aliases, and fallback beige', () => {
    expect(resolveGarmentFabricColor(['black'])).toBe(COLOR_SWATCHES.black);
    expect(resolveGarmentFabricColor(['navy'])).toBe('#253C59');
    expect(resolveGarmentFabricColor(['Xanh rêu'])).toBe('#556547');
    expect(resolveGarmentFabricColor(['trắng'])).toBe(COLOR_SWATCHES.white);
    expect(resolveGarmentFabricColor(['#a1b2c3'])).toBe('#A1B2C3');
    expect(resolveGarmentFabricColor([])).toBe(COLOR_SWATCHES.beige);
    expect(resolveGarmentFabricColor(['unknown-shade'])).toBe(COLOR_SWATCHES.beige);
  });

  it('derives contrasting fabric accent hex safely', () => {
    expect(deriveFabricAccentHex('#FAF8F5')).toMatch(/^#[0-9A-F]{6}$/);
    expect(deriveFabricAccentHex('#1C1917')).toMatch(/^#[0-9A-F]{6}$/);
    expect(deriveFabricAccentHex('invalid')).toBe('#C67D4B');
  });

  it('formats 3-letter destination stamp codes cleanly with diacritics stripped', () => {
    expect(formatDestinationStampCode('Đà Lạt')).toBe('DLI');
    expect(formatDestinationStampCode('Phú Quốc')).toBe('PQC');
    expect(formatDestinationStampCode('Tokyo')).toBe('TYO');
    expect(formatDestinationStampCode('Quy Nhơn')).toBe('QUY');
    expect(formatDestinationStampCode('')).toBe('TRV');
  });

  it('computes packing progress and strap tightness accurately', () => {
    expect(computeSuitcaseVisualMetrics([], [])).toEqual({
      totalCount: 0,
      checkedCount: 0,
      progressPct: 0,
      strapTightness: 0.2,
    });

    const half = computeSuitcaseVisualMetrics(['a', 'b', 'c', 'd'], ['a', 'c', 'extra']);
    expect(half).toEqual({
      totalCount: 4,
      checkedCount: 2,
      progressPct: 50,
      strapTightness: 0.6,
    });
  });

  it('allocates packed garments across the 4 suitcase zones and respects zone caps', () => {
    const samples = buildSampleGarments();
    const byId = new Map<string, GarmentItem>(samples.map((g) => [g.id, g]));
    const packedIds = samples.slice(0, 14).map((g) => g.id);
    const activeDayIds = packedIds.slice(0, 3);
    const checkedIds = [packedIds[0], packedIds[3]];

    const visuals = buildFoldedSuitcaseItems(packedIds, checkedIds, byId, activeDayIds);
    expect(visuals.length).toBeGreaterThan(0);

    const byZone = new Map<string, number>();
    for (const v of visuals) {
      byZone.set(v.zone, (byZone.get(v.zone) ?? 0) + 1);
    }

    expect(byZone.get('left-outfit') ?? 0).toBeLessThanOrEqual(3);
    expect(byZone.get('main-stack') ?? 0).toBeLessThanOrEqual(5);
    expect(byZone.get('knit-roll') ?? 0).toBeLessThanOrEqual(3);
    expect(byZone.get('accessory-pouch') ?? 0).toBeLessThanOrEqual(2);

    const first = visuals.find((v) => v.id === packedIds[0]);
    expect(first?.checked).toBe(true);
  });
});
