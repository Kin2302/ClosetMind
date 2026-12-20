import fs from 'node:fs';
import path from 'node:path';
import { Timestamp } from 'firebase/firestore';
import { describe, expect, it } from 'vitest';
import { buildSampleGarments, detectLoadedSamplePack } from '../sampleGarments';
import { CANONICAL_LIFE_TAGS, isEmbeddableCategory } from '../fashionAiModels';
import { ALL_CATEGORY, formatLastWorn, formatVnd } from '../wardrobeCatalog';
import {
  ALLOWED_FIRESTORE_GARMENT_KEYS,
  buildCreateGarmentPayload,
  buildFavoriteUpdatePayload,
  buildUpdateGarmentPayload,
  buildWornTodayUpdatePayload,
  filterGarments,
  resolveGarmentImageUrl,
  toFirestoreGarmentPayload,
} from '../wardrobeRepo';
import {
  parseRecognitionResult,
  recognitionStatusNotice,
} from '../../lib/garmentMediaService';
import { mapHttpError } from '../../lib/apiClient';

const REQUIRED_FIRESTORE_KEYS = [
  'name',
  'category',
  'colors',
  'details',
  'styleTags',
  'occasions',
  'isFavorite',
  'isSample',
  'wearCount',
  'createdAt',
  'updatedAt',
] as const;

describe('ClosetMind Web Wardrobe Schema & Catalog', () => {
  it('builds Women (46), Men (36), and Both (66) sample packs with existing unique local assets', () => {
    const fixedNow = new Date('2026-12-06T00:00:00.000Z');
    const women = buildSampleGarments(fixedNow);
    const men = buildSampleGarments('men', fixedNow);
    const both = buildSampleGarments('both', fixedNow);

    expect(women).toHaveLength(46);
    expect(men).toHaveLength(36);
    expect(both).toHaveLength(66);

    expect(men.filter((i) => i.category === 'skirt' || i.category === 'dress')).toHaveLength(0);
    expect(men.filter((i) => i.category === 'top')).toHaveLength(13);
    expect(men.filter((i) => i.category === 'pants')).toHaveLength(9);
    expect(men.filter((i) => i.category === 'outerwear')).toHaveLength(7);
    expect(men.filter((i) => i.category === 'shoes')).toHaveLength(6);
    expect(men.filter((i) => i.category === 'accessory')).toHaveLength(1);

    const bothIds = new Set(both.map((s) => s.id));
    expect(bothIds.size).toBe(66);
    const bothAssets = new Set(both.map((s) => s.localAssetPath));
    expect(bothAssets.size).toBe(66);

    for (const pack of [women, men, both]) {
      const ids = new Set(pack.map((s) => s.id));
      expect(ids.size).toBe(pack.length);

      for (const item of pack) {
        expect(item.isSample).toBe(true);
        expect(item.localAssetPath).toMatch(/^assets\/sample_garments\/.+\.jpg$/);
        const assetDiskPath = path.resolve(
          process.cwd(),
          'public',
          item.localAssetPath!,
        );
        expect(fs.existsSync(assetDiskPath)).toBe(true);
      }
    }

    expect(detectLoadedSamplePack(women)).toBe('women');
    expect(detectLoadedSamplePack(men)).toBe('men');
    expect(detectLoadedSamplePack(both)).toBe('both');
    expect(detectLoadedSamplePack([])).toBeNull();
  });

  it('serializes all 3 sample packs strictly within the 21 firestore.rules allowed keys', () => {
    const allowedSet = new Set<string>(ALLOWED_FIRESTORE_GARMENT_KEYS);
    const fixedNow = new Date('2026-12-06T00:00:00.000Z');
    const samples = [
      ...buildSampleGarments('women', fixedNow),
      ...buildSampleGarments('men', fixedNow),
    ];

    for (const item of samples) {
      const payload = toFirestoreGarmentPayload(item);
      const keys = Object.keys(payload);

      for (const key of keys) {
        expect(allowedSet.has(key)).toBe(true);
      }
      for (const reqKey of REQUIRED_FIRESTORE_KEYS) {
        expect(keys).toContain(reqKey);
      }

      expect(typeof payload.name).toBe('string');
      expect((payload.name as string).length).toBeGreaterThanOrEqual(1);
      expect((payload.name as string).length).toBeLessThanOrEqual(120);
      expect(payload.createdAt).toBeInstanceOf(Timestamp);
      expect(payload.updatedAt).toBeInstanceOf(Timestamp);
      expect(typeof payload.wearCount).toBe('number');
      expect(payload.wearCount as number).toBeGreaterThanOrEqual(0);
      expect(payload.wearCount as number).toBeLessThanOrEqual(100000);
      if (payload.price != null) {
        expect(payload.price as number).toBeGreaterThanOrEqual(0);
        expect(payload.price as number).toBeLessThanOrEqual(1_000_000_000);
      }

      expect(typeof item.enLabel).toBe('string');
      expect((item.enLabel as string).length).toBeGreaterThan(0);
      expect(Array.isArray(item.lifeTags)).toBe(true);
      expect((item.lifeTags ?? []).length).toBeGreaterThan(0);
      for (const tag of item.lifeTags ?? []) {
        expect(CANONICAL_LIFE_TAGS).toContain(tag);
      }

      if (isEmbeddableCategory(item.category)) {
        expect(typeof item.embeddingInt8Base64).toBe('string');
        expect((item.embeddingInt8Base64 as string).length).toBeGreaterThan(0);
        expect((item.embeddingInt8Base64 as string).length).toBeLessThanOrEqual(2048);
        expect(typeof item.scale).toBe('number');
        expect(item.scale as number).toBeGreaterThan(0);
        expect(typeof item.embeddingModelVersion).toBe('string');
        expect(payload.embeddingInt8Base64).toBe(item.embeddingInt8Base64);
        expect(payload.scale).toBe(item.scale);
      } else {
        expect(item.embeddingInt8Base64).toBeUndefined();
        expect(item.scale).toBeUndefined();
        expect(payload.embeddingInt8Base64).toBeUndefined();
        expect(payload.scale).toBeUndefined();
      }
    }
  });

  it('filters garments by category and Vietnamese search query accurately', () => {
    const samples = buildSampleGarments(new Date('2026-12-06T00:00:00.000Z'));

    expect(filterGarments(samples, ALL_CATEGORY, '')).toHaveLength(46);
    expect(filterGarments(samples, 'outerwear', '')).toHaveLength(6);
    expect(filterGarments(samples, ALL_CATEGORY, 'trench')).toHaveLength(1);
    expect(filterGarments(samples, 'top', 'xanh dương')).toHaveLength(2);
    expect(filterGarments(samples, 'shoes', 'blazer')).toHaveLength(0);
  });

  it('formats VND currency, relative wear dates, and garment image URLs', () => {
    expect(formatVnd(290000)).toBe('290.000 ₫');

    const now = new Date('2026-12-06T12:00:00.000Z');
    expect(formatLastWorn(null, now)).toBe('Chưa mặc lần nào');
    expect(formatLastWorn(new Date('2026-12-06T08:00:00.000Z'), now)).toBe('Mặc hôm nay');
    expect(formatLastWorn(new Date('2026-12-05T12:00:00.000Z'), now)).toBe('Mặc hôm qua');
    expect(formatLastWorn(new Date('2026-12-01T12:00:00.000Z'), now)).toBe('Mặc 5 ngày trước');

    expect(
      resolveGarmentImageUrl({
        imageUrl: 'https://res.cloudinary.com/demo/image.webp',
        localAssetPath: 'assets/sample_garments/top_white_tee.jpg',
      }),
    ).toBe('https://res.cloudinary.com/demo/image.webp');

    expect(
      resolveGarmentImageUrl({
        imageUrl: null,
        localAssetPath: 'assets/sample_garments/top_white_tee.jpg',
      }),
    ).toBe('/assets/sample_garments/top_white_tee.jpg');
  });

  it('has all 6 studio showcase images extracted under public/assets/studio', () => {
    for (const filename of [
      'hero.png',
      'before.png',
      'after.png',
      'flat.png',
      'hero_ivory_shirt.png',
      'login_cartoon_poster.png',
    ]) {
      const studioPath = path.resolve(
        process.cwd(),
        'public',
        'assets',
        'studio',
        filename,
      );
      expect(fs.existsSync(studioPath)).toBe(true);
    }
  });

  it('has the login trailer video and cropped poster under public/assets/trailer', () => {
    for (const filename of [
      'closetmind_trailer.mp4',
      'closetmind_trailer_poster.jpg',
    ]) {
      const trailerPath = path.resolve(
        process.cwd(),
        'public',
        'assets',
        'trailer',
        filename,
      );
      expect(fs.existsSync(trailerPath)).toBe(true);
    }
  });

  it('builds Firestore favorite and worn-today update payloads within allowed mutable fields', () => {
    const allowedSet = new Set<string>(ALLOWED_FIRESTORE_GARMENT_KEYS);

    const favPayload = buildFavoriteUpdatePayload(true);
    const favKeys = Object.keys(favPayload);
    expect(favKeys).toEqual(['isFavorite', 'updatedAt']);
    for (const key of favKeys) {
      expect(allowedSet.has(key)).toBe(true);
    }
    expect(favPayload.isFavorite).toBe(true);

    const wornPayload = buildWornTodayUpdatePayload();
    const wornKeys = Object.keys(wornPayload);
    expect(wornKeys).toEqual(['wearCount', 'lastWornAt', 'updatedAt']);
    for (const key of wornKeys) {
      expect(allowedSet.has(key)).toBe(true);
    }
    expect(wornKeys).not.toContain('createdAt');
    expect(wornKeys).not.toContain('isSample');
  });

  it('builds Firestore create & update garment payloads within firestore.rules constraints', () => {
    const allowedSet = new Set<string>(ALLOWED_FIRESTORE_GARMENT_KEYS);

    const createPayload = buildCreateGarmentPayload({
      name: '  Áo cardigan len kem  ',
      category: 'outerwear',
      subcategory: 'Áo cardigan',
      colors: ['beige', 'white'],
      pattern: 'solid',
      fit: 'relaxed',
      formality: 'smart_casual',
      weatherWeight: 'medium',
      details: ['Cài nút trước'],
      styleTags: ['tối giản'],
      occasions: ['work', 'casual'],
      price: 450000,
      imageUrl: 'https://res.cloudinary.com/demo/image/upload/v1/cardigan.jpg',
      imagePublicId: 'closetmind/u1/garments/cardigan',
    });

    const createKeys = Object.keys(createPayload);
    expect(createKeys).toHaveLength(21);
    for (const key of createKeys) {
      expect(allowedSet.has(key)).toBe(true);
    }
    for (const reqKey of REQUIRED_FIRESTORE_KEYS) {
      expect(createKeys).toContain(reqKey);
    }
    expect(createPayload.name).toBe('Áo cardigan len kem');
    expect(createPayload.isSample).toBe(false);
    expect(createPayload.isFavorite).toBe(false);
    expect(createPayload.wearCount).toBe(0);
    expect(createPayload.lastWornAt).toBeNull();
    expect(createPayload.localAssetPath).toBeNull();

    expect(() =>
      buildCreateGarmentPayload({
        name: '   ',
        category: 'top',
        subcategory: null,
        colors: [],
        pattern: null,
        fit: null,
        formality: null,
        weatherWeight: null,
        details: [],
        styleTags: [],
        occasions: [],
        price: null,
      }),
    ).toThrow();

    expect(() =>
      buildCreateGarmentPayload({
        name: 'Áo thun',
        category: 'top',
        subcategory: null,
        colors: [],
        pattern: null,
        fit: null,
        formality: null,
        weatherWeight: null,
        details: [],
        styleTags: [],
        occasions: [],
        price: -100,
      }),
    ).toThrow();

    const editPayload = buildUpdateGarmentPayload({
      name: 'Áo cardigan mới',
      category: 'outerwear',
      subcategory: null,
      colors: ['beige'],
      pattern: 'solid',
      fit: 'relaxed',
      formality: null,
      weatherWeight: null,
      details: [],
      styleTags: [],
      occasions: ['casual'],
      price: 480000,
    });
    const editKeys = Object.keys(editPayload);
    for (const key of editKeys) {
      expect(allowedSet.has(key)).toBe(true);
    }
    expect(editKeys).not.toContain('createdAt');
    expect(editKeys).not.toContain('isSample');

    expect(ALLOWED_FIRESTORE_GARMENT_KEYS).toHaveLength(26);

    const clearedPayload = buildUpdateGarmentPayload(
      {
        name: 'Túi tote',
        category: 'accessory',
        subcategory: null,
        colors: ['black'],
        pattern: 'solid',
        fit: null,
        formality: null,
        weatherWeight: null,
        details: [],
        styleTags: [],
        occasions: ['casual'],
        price: null,
      },
      { clearEmbedding: true },
    );
    expect(clearedPayload.enLabel).toBeNull();
    expect(clearedPayload.lifeTags).toBeNull();
    expect(clearedPayload.embeddingInt8Base64).toBeNull();
    expect(clearedPayload.scale).toBeNull();
    expect(clearedPayload.embeddingModelVersion).toBeNull();
    expect(editKeys).not.toContain('wearCount');
    expect(editKeys).not.toContain('imageUrl');

    const editWithImagePayload = buildUpdateGarmentPayload(
      {
        name: 'Áo cardigan mới',
        category: 'outerwear',
        subcategory: null,
        colors: ['beige'],
        pattern: 'solid',
        fit: 'relaxed',
        formality: null,
        weatherWeight: null,
        details: [],
        styleTags: [],
        occasions: ['casual'],
        price: 480000,
        imageUrl: 'https://res.cloudinary.com/demo/image/upload/v2/cardigan.jpg',
        imagePublicId: 'closetmind/u1/garments/cardigan-v2',
      },
      { replaceImage: true },
    );
    expect(editWithImagePayload.imageUrl).toBe(
      'https://res.cloudinary.com/demo/image/upload/v2/cardigan.jpg',
    );
    expect(editWithImagePayload.imagePublicId).toBe('closetmind/u1/garments/cardigan-v2');
    expect(editWithImagePayload.localAssetPath).toBeNull();
  });

  it('parses garment recognition results safely and formats non-single notices', () => {
    const parsedSingle = parseRecognitionResult({
      imageStatus: 'single',
      name: '  Áo blazer dạ  ',
      category: 'outerwear',
      subcategory: 'Blazer',
      colors: ['black', 'invalid_color', 'beige'],
      pattern: 'solid',
      fit: 'regular',
      details: ['Hai túi trước'],
      styleTags: ['công sở'],
      formality: 'formal',
      weatherWeight: 'heavy',
    });

    expect(parsedSingle.imageStatus).toBe('single');
    expect(parsedSingle.name).toBe('Áo blazer dạ');
    expect(parsedSingle.colors).toEqual(['black', 'beige']);
    expect(recognitionStatusNotice('single')).toBeNull();

    const parsedMultiple = parseRecognitionResult({
      imageStatus: 'multiple',
      name: 'Ignored',
      category: 'top',
      colors: ['white'],
    });
    expect(parsedMultiple.imageStatus).toBe('multiple');
    expect(parsedMultiple.name).toBe('');
    expect(parsedMultiple.colors).toEqual([]);
    expect(recognitionStatusNotice('multiple')).toContain('nhiều món');
    expect(recognitionStatusNotice('unclear')).toContain('mờ');
    expect(recognitionStatusNotice('none')).toContain('chưa nhận ra');
  });

  it('preserves curated .NET 10 ProblemDetails messages on 5xx/429 and ignores generic HTML or titles', () => {
    const configErr = mapHttpError(
      503,
      JSON.stringify({
        title: 'Chưa cấu hình Gemini:ApiKey trên API.',
        status: 503,
      }),
    );
    expect(configErr.statusCode).toBe(503);
    expect(configErr.message).toBe('Chưa cấu hình Gemini:ApiKey trên API.');

    const genericGatewayErr = mapHttpError(
      502,
      JSON.stringify({ title: 'Bad Gateway', status: 502 }),
    );
    expect(genericGatewayErr.statusCode).toBe(502);
    expect(genericGatewayErr.message).toBe(
      'Máy chủ AI đang bận hoặc đang khởi động. Bạn vẫn có thể nhập thông tin thủ công.',
    );

    const htmlErr = mapHttpError(502, '<html><body>502 Bad Gateway</body></html>');
    expect(htmlErr.message).toBe(
      'Máy chủ AI đang bận hoặc đang khởi động. Bạn vẫn có thể nhập thông tin thủ công.',
    );

    const quotaErr = mapHttpError(
      429,
      JSON.stringify({
        title: 'Bạn đã dùng hết lượt AI trong ngày. Vui lòng thử lại vào ngày mai.',
        status: 429,
      }),
    );
    expect(quotaErr.statusCode).toBe(429);
    expect(quotaErr.message).toBe(
      'Bạn đã dùng hết lượt AI trong ngày. Vui lòng thử lại vào ngày mai.',
    );
  });
});
