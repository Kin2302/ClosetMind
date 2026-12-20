import { describe, expect, it } from 'vitest';
import { Timestamp } from 'firebase/firestore';
import {
  applyRoomLookSlotSelection,
  buildRoomInviteUrl,
  buildRoomTryOnCacheKey,
  cleanCloudinaryImageUrl,
  cleanHttpsUrl,
  cleanLocalAssetPath,
  computeLookSignature,
  computeLookTryOnGarmentKey,
  defaultFramePosition,
  defaultFrameSlotFor,
  extractRoomCode,
  FRAME_TOTAL_HEIGHT,
  FRAME_WIDTH,
  garmentToRoomSnapshot,
  generateRoomCode,
  getAiWingWidth,
  getLookTryOnResults,
  isOwnedRoomTryOnPublicId,
  isValidRoomCode,
  memberFromMap,
  MOODBOARD_WIDTH,
  resolveNonOverlappingFrameOrigins,
  resolveSafeLookFrameOrigin,
  resolveSnapshotImageUrl,
  toBoardItemMap,
  toFittingRoomMap,
  toMemberMap,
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

  it('lays out 5 outfit frames in a non-overlapping 3-top 2-bottom grid and heals legacy 0..1 coordinates', () => {
    const rects = Array.from({ length: 5 }, (_, i) => {
      const pos = defaultFramePosition(i);
      return {
        x1: pos.x,
        y1: pos.y,
        x2: pos.x + FRAME_WIDTH,
        y2: pos.y + FRAME_TOTAL_HEIGHT,
      };
    });

    for (let i = 0; i < rects.length; i++) {
      for (let j = i + 1; j < rects.length; j++) {
        const a = rects[i];
        const b = rects[j];
        const overlaps = !(a.x2 <= b.x1 || b.x2 <= a.x1 || a.y2 <= b.y1 || b.y2 <= a.y1);
        expect(overlaps).toBe(false);
      }
    }

    expect(resolveSafeLookFrameOrigin({ frameX: 0.22, frameY: 0.52 }, 2)).toEqual(
      defaultFramePosition(2),
    );
    expect(resolveSafeLookFrameOrigin({ frameX: 260, frameY: 180 }, 2)).toEqual({
      x: 260,
      y: 180,
    });
  });

  it('shifts right-hand frames when an AI wing opens and restores them when collapsed', () => {
    const pos0 = defaultFramePosition(0);
    const pos1 = defaultFramePosition(1);
    const pos3 = defaultFramePosition(3);
    const looks = [
      { id: 'look_1', frameX: pos0.x, frameY: pos0.y },
      { id: 'look_2', frameX: pos1.x, frameY: pos1.y },
      { id: 'look_3', frameX: pos3.x, frameY: pos3.y }, // different row (y = 630)
    ];

    const singleWing = getAiWingWidth(1, true);
    const shifted = resolveNonOverlappingFrameOrigins(looks, { look_1: singleWing });
    expect(shifted.look_1).toEqual(pos0);
    expect(shifted.look_2.x).toBeGreaterThanOrEqual(
      shifted.look_1.x + FRAME_WIDTH + singleWing + 24,
    );
    expect(shifted.look_2.y).toBe(pos1.y);
    // Different row is untouched
    expect(shifted.look_3).toEqual(pos3);

    // Collapsing wing restores original position
    const restored = resolveNonOverlappingFrameOrigins(looks, { look_1: 0 });
    expect(restored.look_2).toEqual(pos1);

    // Clamping near MOODBOARD_WIDTH terminates cleanly
    const edgeLooks = [
      { id: 'a', frameX: MOODBOARD_WIDTH - 400, frameY: 110 },
      { id: 'b', frameX: MOODBOARD_WIDTH - 360, frameY: 110 },
    ];
    const clamped = resolveNonOverlappingFrameOrigins(edgeLooks, {
      a: getAiWingWidth(2, true),
    });
    expect(clamped.b.x).toBeLessThanOrEqual(MOODBOARD_WIDTH - FRAME_WIDTH - 24);
  });

  it('preserves Google https avatar URLs in member maps and rejects http/oversized URLs', () => {
    const googleAvatar = 'https://lh3.googleusercontent.com/a/ACg8ocK_example_avatar=s96-c';
    expect(cleanHttpsUrl(googleAvatar)).toBe(googleAvatar);
    expect(cleanHttpsUrl('http://example.com/avatar.jpg')).toBeNull();
    expect(cleanHttpsUrl('https://a')).toBeNull();
    expect(cleanHttpsUrl(`https://example.com/${'a'.repeat(1000)}`)).toBeNull();

    const now = new Date('2026-12-16T00:00:00.000Z');
    const serialized = toMemberMap({
      uid: 'u-google',
      displayName: 'Minh',
      photoUrl: googleAvatar,
      role: 'host',
      joinedAt: now,
      lastActiveAt: now,
    });
    expect(serialized.photoUrl).toBe(googleAvatar);

    const parsed = memberFromMap('u-google', {
      uid: 'u-google',
      displayName: 'Minh',
      photoUrl: googleAvatar,
      role: 'host',
      joinedAt: Timestamp.fromDate(now),
      lastActiveAt: Timestamp.fromDate(now),
    });
    expect(parsed.photoUrl).toBe(googleAvatar);
  });

  it('matches room tryOnCache entries by sorted entryId keys from Flutter or Web', () => {
    const now = new Date('2026-12-16T00:00:00.000Z');
    const sample = buildSampleGarments();
    const top = garmentToRoomSnapshot(
      sample.find((g) => g.category === 'top')!,
      'host1',
      'Host',
      now,
    );
    const pants = garmentToRoomSnapshot(
      sample.find((g) => g.category === 'pants')!,
      'host1',
      'Host',
      now,
    );
    const sortedKey = [top.entryId, pants.entryId].sort().join(',');

    const results = getLookTryOnResults(
      { id: 'look_1', items: [pants, top], tryOnPreview: null },
      [
        {
          cacheKey: 'model:female|sorted|flat-lay',
          garmentEntryId: sortedKey,
          garmentName: 'Top + Pants',
          personMode: 'standardModel',
          modelPresetId: 'female',
          resultImageUrl: 'https://res.cloudinary.com/demo/image/upload/v1/tryon.png',
          resultPublicId: null,
          createdByUid: 'host1',
          createdAt: now,
        },
      ],
    );
    expect(results).toHaveLength(1);
    expect(results[0].garmentEntryId).toBe(sortedKey);
  });
});
