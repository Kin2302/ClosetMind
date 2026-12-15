import { describe, expect, it, vi } from 'vitest';
import {
  CANONICAL_LIFE_TAGS,
  isEmbeddableCategory,
  isValidEmbedScale,
  parseMissingItems,
  parseUnderstood,
  sanitizeLifeTags,
} from '../fashionAiModels';
import { buildSampleGarments } from '../sampleGarments';
import {
  cancelPendingGarmentEmbed,
  shouldReembedGarment,
  triggerBackgroundGarmentEmbed,
} from '../../lib/garmentEmbedService';

describe('fashionAiModels & garmentEmbedService', () => {
  it('validates canonical 22 lifeTags, scale, understood, and missingItems', () => {
    expect(CANONICAL_LIFE_TAGS).toHaveLength(22);
    expect(sanitizeLifeTags(['WOMENSWEAR', 'unknown_tag', 'womenswear', 'rain_friendly'])).toEqual([
      'womenswear',
      'rain_friendly',
    ]);
    expect(isEmbeddableCategory('top')).toBe(true);
    expect(isEmbeddableCategory('dress')).toBe(true);
    expect(isEmbeddableCategory('accessory')).toBe(false);
    expect(isEmbeddableCategory('unknown')).toBe(false);

    expect(isValidEmbedScale(0.0028)).toBe(true);
    expect(isValidEmbedScale(0)).toBe(false);
    expect(isValidEmbedScale(-1)).toBe(false);
    expect(isValidEmbedScale(1001)).toBe(false);

    expect(parseUnderstood(['  Đi làm ', 'đi làm', '', 'Trời nắng'])).toEqual([
      'Đi làm',
      'Trời nắng',
    ]);
    expect(
      parseMissingItems([
        { targetCategory: 'outerwear', reason: 'Thiếu áo khoác mỏng', suggestedQueryEn: 'light blazer' },
        { targetCategory: '', reason: 'invalid' },
      ]),
    ).toEqual([
      {
        targetCategory: 'outerwear',
        reason: 'Thiếu áo khoác mỏng',
        suggestedQueryEn: 'light blazer',
      },
    ]);
  });

  it('determines when an edited garment needs re-embedding', () => {
    const base = {
      ...buildSampleGarments(new Date('2026-12-06T00:00:00.000Z'))[0],
      isSample: false,
      embeddingInt8Base64: 'AAAA',
      scale: 0.003,
    };

    // Only price/occasions changed + existing vector -> skip
    expect(
      shouldReembedGarment(
        base,
        {
          name: base.name,
          category: base.category,
          subcategory: base.subcategory,
          colors: base.colors,
          pattern: base.pattern,
          fit: base.fit,
          formality: base.formality,
          weatherWeight: base.weatherWeight,
          details: base.details,
          styleTags: base.styleTags,
        },
        { replaceImage: false },
      ),
    ).toBe(false);

    // Name changed -> re-embed
    expect(
      shouldReembedGarment(
        base,
        {
          name: 'Áo sơ mi mới',
          category: base.category,
          subcategory: base.subcategory,
          colors: base.colors,
          pattern: base.pattern,
          fit: base.fit,
          formality: base.formality,
          weatherWeight: base.weatherWeight,
          details: base.details,
          styleTags: base.styleTags,
        },
        { replaceImage: false },
      ),
    ).toBe(true);

    // Changing to accessory or sample -> never re-embed
    expect(
      shouldReembedGarment(
        base,
        {
          name: base.name,
          category: 'accessory',
          subcategory: null,
          colors: base.colors,
          pattern: null,
          fit: null,
          formality: null,
          weatherWeight: null,
          details: [],
          styleTags: [],
        },
        { replaceImage: true },
      ),
    ).toBe(false);
  });

  it('runs background embed, maps modelVersion -> embeddingModelVersion, and respects cancel guard', async () => {
    const apiPost = vi.fn(async () => ({
      itemId: 'g1',
      skipped: false,
      enLabel: 'white cotton shirt',
      lifeTags: ['womenswear', 'unisex'],
      embeddingInt8Base64: 'AQID',
      scale: 0.0028,
      modelVersion: 'marqo-fashionsiglip-75-25-int8-v1',
    }));
    const savePatch = vi.fn(async () => undefined);

    const snapshot = {
      name: 'Áo sơ mi trắng',
      category: 'top',
      subcategory: 'Áo sơ mi',
      colors: ['white'],
      pattern: 'solid',
      fit: 'regular',
      formality: 'smart_casual',
      weatherWeight: 'light',
      details: [],
      styleTags: ['tối giản'],
    };

    // Skips sample & accessory
    await triggerBackgroundGarmentEmbed({
      uid: 'u1',
      garmentId: 'g_sample',
      isSample: true,
      snapshot,
      imageUrl: null,
      refreshMetadata: true,
      apiPost,
      savePatch,
    });
    expect(apiPost).not.toHaveBeenCalled();

    // Normal embed saves patch
    await triggerBackgroundGarmentEmbed({
      uid: 'u1',
      garmentId: 'g1',
      snapshot,
      imageUrl: 'https://res.cloudinary.com/demo/image/upload/v1/shirt.jpg',
      refreshMetadata: false,
      apiPost,
      savePatch,
    });
    expect(apiPost).toHaveBeenCalledTimes(1);
    expect(savePatch).toHaveBeenCalledWith('u1', 'g1', {
      enLabel: 'white cotton shirt',
      lifeTags: ['womenswear', 'unisex'],
      embeddingInt8Base64: 'AQID',
      scale: 0.0028,
      embeddingModelVersion: 'marqo-fashionsiglip-75-25-int8-v1',
    });

    // Cancel in-flight prevents stale writeback
    savePatch.mockClear();
    const slowApi = vi.fn(async () => {
      cancelPendingGarmentEmbed('g2');
      return {
        itemId: 'g2',
        skipped: false,
        enLabel: 'stale',
        lifeTags: ['unisex'],
        embeddingInt8Base64: 'AQID',
        scale: 0.0028,
        modelVersion: 'v1',
      };
    });
    await triggerBackgroundGarmentEmbed({
      uid: 'u1',
      garmentId: 'g2',
      snapshot,
      imageUrl: null,
      refreshMetadata: true,
      apiPost: slowApi,
      savePatch,
    });
    expect(savePatch).not.toHaveBeenCalled();
  });
});
