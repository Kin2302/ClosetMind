import { describe, expect, it } from 'vitest';
import { getFloatingCardAnchor, HERO_OUTFITS, wrapOutfitIndex } from '../heroOutfits';

describe('heroOutfits', () => {
  it('defines 3 cohesive studio outfits with Roman numerals and valid local asset paths', () => {
    expect(HERO_OUTFITS).toHaveLength(3);
    const ids = new Set(HERO_OUTFITS.map((o) => o.id));
    expect(ids.size).toBe(3);

    expect(HERO_OUTFITS.map((o) => o.romanNumeral)).toEqual(['I', 'II', 'III']);

    for (const outfit of HERO_OUTFITS) {
      expect(outfit.shortLabel.trim().length).toBeGreaterThan(0);
      expect(outfit.cardTitle.trim().length).toBeGreaterThan(0);
      expect(outfit.title.trim().length).toBeGreaterThan(0);
      expect(outfit.weatherLabel.trim().length).toBeGreaterThan(0);
      expect(outfit.modelImage.startsWith('/assets/')).toBe(true);
      expect(outfit.cardImage.startsWith('/assets/')).toBe(true);
    }
  });

  it('wraps outfit indexes cleanly across bounds', () => {
    expect(wrapOutfitIndex(0)).toBe(0);
    expect(wrapOutfitIndex(3)).toBe(0);
    expect(wrapOutfitIndex(-1)).toBe(2);
    expect(wrapOutfitIndex(4)).toBe(1);
  });

  it('positions the 3 floating cards on both sides clear of the center model', () => {
    const anchors = HERO_OUTFITS.map((_, i) => getFloatingCardAnchor(i, 1));
    expect(anchors[0][0]).toBeLessThan(-1.2);
    expect(anchors[1][0]).toBeGreaterThan(1.2);
    expect(anchors[2][0]).toBeGreaterThan(1.2);
    expect(anchors[1][1]).toBeGreaterThan(anchors[2][1]);
  });
});
