import { describe, expect, it } from 'vitest';
import { Timestamp } from 'firebase/firestore';
import {
  applyRoomLookSlotSelection,
  buildRoomInviteUrl,
  buildRoomTryOnCacheKey,
  cleanCloudinaryImageUrl,
  cleanLocalAssetPath,
  computeLookSignature,
  computeLookTryOnGarmentKey,
  defaultFrameSlotFor,
  extractRoomCode,
  garmentToRoomSnapshot,
  generateRoomCode,
  getLookTryOnResults,
  isOwnedRoomTryOnPublicId,
  isValidRoomCode,
  resolveSnapshotImageUrl,
  toBoardItemMap,
  toFittingRoomMap,
  toTryOnResultMap,
  tryOnResultFromMap,
} from '../fittingRoomModels';
import { buildSampleGarments } from '../sampleGarments';

describe('fittingRoomModels', () => {
  it('generates and validates 6-char room codes excluding ambiguous chars', () => {
    for (let i = 0; i < 20; i++) {
      const code = generateRoomCode();
      expect(code).toHaveLength(6);
      expect(isValidRoomCode(code)).toBe(true);
      expect(code).not.toMatch(/[01OI]/);
    }
    expect(isValidRoomCode('ABC234')).toBe(true);
    expect(isValidRoomCode('ABC01O')).toBe(false);
  });

  it('extracts room code from raw text, web URLs, deep links, and invite messages', () => {
    expect(extractRoomCode('atel26')).toBe('ATEL26');
    expect(extractRoomCode('https://closetmind-9980c.web.app/app/rooms/ab34xy')).toBe('AB34XY');
    expect(extractRoomCode('closetmind://fitting-room/xy78mn')).toBe('XY78MN');
    expect(extractRoomCode('Vào phòng nhé! Mã phòng: #K9P2MN.')).toBe('K9P2MN');
    expect(extractRoomCode('Mã sai 123')).toBeNull();
  });

  it('builds canonical invite URL', () => {
    expect(buildRoomInviteUrl('atel26', 'https://closetmind-9980c.web.app')).toBe(
      'https://closetmind-9980c.web.app/app/rooms/ATEL26',
    );
  });

  it('computes default frame slot and replaces conflicting clothing slots', () => {
    const samples = buildSampleGarments();
    const top = garmentToRoomSnapshot(
      samples.find((g) => g.category === 'top')!,
      'u1',
      'Minh Anh',
    );
    const pants = garmentToRoomSnapshot(
      samples.find((g) => g.category === 'pants')!,
      'u1',
      'Minh Anh',
    );
    const dress = garmentToRoomSnapshot(
      samples.find((g) => g.category === 'dress')!,
      'u1',
      'Minh Anh',
    );
    const shoes = garmentToRoomSnapshot(
      samples.find((g) => g.category === 'shoes')!,
      'u1',
      'Minh Anh',
    );

    let items = applyRoomLookSlotSelection([], top);
    items = applyRoomLookSlotSelection(items, pants);
    items = applyRoomLookSlotSelection(items, shoes);
    expect(items).toHaveLength(3);

    // Dress replaces top + pants, keeps shoes
    items = applyRoomLookSlotSelection(items, dress);
    expect(items.map((i) => i.category)).toEqual(['shoes', 'dress']);

    // Toggling same dress removes it
    items = applyRoomLookSlotSelection(items, dress);
    expect(items.map((i) => i.category)).toEqual(['shoes']);

    const outerSlot = defaultFrameSlotFor('outerwear', [top]);
    expect(outerSlot.posX).toBe(0.62);
  });

  it('computes stable look signature and try-on cache key regardless of order', () => {
    const samples = buildSampleGarments();
    const a = garmentToRoomSnapshot(samples[0], 'u1', 'An');
    const b = garmentToRoomSnapshot(samples[1], 'u2', 'Bình');

    expect(computeLookSignature([a, b])).toBe(computeLookSignature([b, a]));
    expect(buildRoomTryOnCacheKey('model:female', [a.entryId, b.entryId])).toBe(
      buildRoomTryOnCacheKey('model:female', [b.entryId, a.entryId]),
    );
  });

  it('serializes Firestore payloads with exact allowed keys and no undefined values', () => {
    const samples = buildSampleGarments();
    const snap = garmentToRoomSnapshot(samples[0], 'u1', 'Minh Anh');
    const boardMap = toBoardItemMap({ ...snap, posX: 0.5, posY: 0.3, scale: 1, zIndex: 2 });
    expect(Object.values(boardMap).some((v) => v === undefined)).toBe(false);
    expect(Object.keys(boardMap)).toEqual(
      expect.arrayContaining([
        'entryId',
        'garmentId',
        'ownerUid',
        'ownerName',
        'name',
        'category',
        'colors',
      ]),
    );

    const tryOnMap = toTryOnResultMap({
      cacheKey: 'k1',
      garmentEntryId: snap.entryId,
      garmentName: snap.name,
      personMode: 'standardModel',
      modelPresetId: 'female',
      resultImageUrl: 'https://res.cloudinary.com/demo/image/upload/v1/result.png',
      resultPublicId: 'closetmind/u1/tryon-results/abc',
      createdByUid: 'u1',
      createdAt: new Date(),
    });
    expect(Object.keys(tryOnMap).sort()).toEqual([
      'cacheKey',
      'createdAt',
      'createdByUid',
      'garmentEntryId',
      'garmentName',
      'modelPresetId',
      'personMode',
      'resultImageUrl',
      'resultPublicId',
    ]);

    const roomMap = toFittingRoomMap({
      roomCode: 'DEMO26',
      hostUid: 'u1',
      hostName: 'Minh Anh',
      title: 'Phòng thử',
      allowGuestContribute: true,
      status: 'open',
      boardItems: [],
      tryOnPreview: null,
      tryOnCache: [],
      createdAt: new Date(),
      updatedAt: new Date(),
    });
    expect(Object.keys(roomMap).sort()).toEqual([
      'allowGuestContribute',
      'boardItems',
      'createdAt',
      'hostName',
      'hostUid',
      'roomCode',
      'status',
      'title',
      'tryOnCache',
      'tryOnPreview',
      'updatedAt',
    ]);
  });

  it('collects multiple AI try-on results for the same look without duplicates', () => {
    const samples = buildSampleGarments();
    const top = garmentToRoomSnapshot(samples.find((g) => g.category === 'top')!, 'u1', 'An');
    const shoes = garmentToRoomSnapshot(samples.find((g) => g.category === 'shoes')!, 'u1', 'An');
    const garmentKey = computeLookTryOnGarmentKey([shoes, top]);
    expect(garmentKey).toBe(top.entryId);

    const first = {
      cacheKey: 'model:female|k',
      garmentEntryId: garmentKey,
      garmentName: top.name,
      personMode: 'standardModel' as const,
      modelPresetId: 'female',
      resultImageUrl: 'https://res.cloudinary.com/demo/image/upload/v1/r1.png',
      resultPublicId: null,
      createdByUid: 'u1',
      createdAt: new Date(),
    };
    const second = {
      ...first,
      cacheKey: 'model:male|k',
      modelPresetId: 'male',
      resultImageUrl: 'https://res.cloudinary.com/demo/image/upload/v1/r2.png',
      createdByUid: 'u2',
    };

    const collected = getLookTryOnResults(
      { id: 'look_1', items: [top, shoes], tryOnPreview: second },
      [second, first],
    );
    expect(collected).toHaveLength(2);
    expect(collected.map((c) => c.createdByUid)).toEqual(['u2', 'u1']);
  });

  it('rejects non-Cloudinary URLs, backslash/dotdot localAssetPath, javascript: URLs, and non-tryon publicIds', () => {
    expect(cleanCloudinaryImageUrl('https://res.cloudinary.com/demo/image/upload/v1/x.png')).toBe(
      'https://res.cloudinary.com/demo/image/upload/v1/x.png',
    );
    expect(cleanCloudinaryImageUrl('https://attacker.example/evil.png')).toBeNull();
    expect(cleanCloudinaryImageUrl('http://res.cloudinary.com/demo/x.png')).toBeNull();
    expect(cleanCloudinaryImageUrl('javascript:alert(1)')).toBeNull();

    expect(cleanLocalAssetPath('/assets/sample_garments/top_white_tee.jpg')).toBe(
      'assets/sample_garments/top_white_tee.jpg',
    );
    expect(cleanLocalAssetPath('\\\\attacker.example/x.png')).toBeNull();
    expect(cleanLocalAssetPath('assets/../secret.txt')).toBeNull();

    expect(
      resolveSnapshotImageUrl({
        imageUrl: 'https://attacker.example/track.png',
        localAssetPath: '\\\\attacker.example/x.png',
      }),
    ).toBeNull();

    expect(isOwnedRoomTryOnPublicId('closetmind/u1/tryon-results/abc123', 'u1')).toBe(true);
    expect(isOwnedRoomTryOnPublicId('closetmind/u1/garments/abc123', 'u1')).toBe(false);
    expect(isOwnedRoomTryOnPublicId('closetmind/u2/tryon-results/abc123', 'u1')).toBe(false);
    expect(isOwnedRoomTryOnPublicId('closetmind/u1/tryon-results/../u2/x', 'u1')).toBe(false);
  });

  it('preserves raw Firestore Timestamp precision across tryOnResult round-trip', () => {
    const preciseTs = new Timestamp(1700000000, 123456000);
    const parsed = tryOnResultFromMap({
      cacheKey: 'model:female|k',
      garmentEntryId: 'k',
      garmentName: 'Áo sơ mi',
      personMode: 'standardModel',
      modelPresetId: 'female',
      resultImageUrl: 'https://res.cloudinary.com/demo/image/upload/v1/r1.png',
      resultPublicId: 'closetmind/u1/tryon-results/r1',
      createdByUid: 'u1',
      createdAt: preciseTs,
    });
    expect(parsed.rawCreatedAt).toBe(preciseTs);
    const serialized = toTryOnResultMap(parsed);
    expect(serialized.createdAt).toBe(preciseTs);
  });
});
