import { Timestamp } from 'firebase/firestore';
import type { GarmentItem } from './sampleGarments';
import { isTryOnClothingSupported } from './tryOnModels';

export const ROOM_CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
export const MOODBOARD_WIDTH = 2000;
export const MOODBOARD_HEIGHT = 1400;
export const FRAME_WIDTH = 300;
export const FRAME_HEADER_HEIGHT = 48;
export const FRAME_BODY_HEIGHT = 336;
export const FRAME_FOOTER_HEIGHT = 58;
export const FRAME_TOTAL_HEIGHT =
  FRAME_HEADER_HEIGHT + FRAME_BODY_HEIGHT + FRAME_FOOTER_HEIGHT;
export const AI_WING_SINGLE_WIDTH = 248;
export const AI_WING_CARD_WIDTH = 216;

export const MAX_LOOKS = 6;
export const MAX_LOOK_ITEMS = 6;
export const MAX_SCRATCHPAD_ITEMS = 10;
export const MAX_TRY_ON_CACHE = 5;
export const MAX_COMMENT_LENGTH = 200;

export type RoomStatus = 'open' | 'closed';
export type RoomMemberRole = 'host' | 'guest';
export type RoomVoteReaction = 'heart' | 'fire';
export type RoomTryOnPersonMode = 'standardModel' | 'personalPhoto';

export interface RoomGarmentSnapshot {
  entryId: string;
  garmentId: string;
  ownerUid: string;
  ownerName: string;
  name: string;
  category: string;
  colors: string[];
  imageUrl: string | null;
  localAssetPath: string | null;
  posX?: number;
  posY?: number;
  scale?: number;
  zIndex?: number;
  addedAt: Date;
}

export interface RoomTryOnResult {
  cacheKey: string;
  garmentEntryId: string;
  garmentName: string;
  personMode: RoomTryOnPersonMode;
  modelPresetId: string | null;
  resultImageUrl: string;
  resultPublicId: string | null;
  createdByUid: string;
  createdAt: Date;
  rawCreatedAt?: Timestamp;
}

export interface RoomOutfitLook {
  id: string;
  title: string;
  authorUid: string;
  authorName: string;
  items: RoomGarmentSnapshot[];
  tryOnPreview: RoomTryOnResult | null;
  frameX?: number;
  frameY?: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface FittingRoom {
  roomCode: string;
  hostUid: string;
  hostName: string;
  title: string;
  allowGuestContribute: boolean;
  status: RoomStatus;
  boardItems: RoomGarmentSnapshot[];
  tryOnPreview: RoomTryOnResult | null;
  tryOnCache: RoomTryOnResult[];
  activeLookCount?: number;
  totalGarmentCount?: number;
  createdAt: Date;
  updatedAt: Date;
}

export interface RoomMember {
  uid: string;
  displayName: string;
  photoUrl: string | null;
  role: RoomMemberRole;
  joinedAt: Date;
  lastActiveAt: Date;
}

export interface RoomVote {
  lookId: string;
  uid: string;
  displayName: string;
  reaction: RoomVoteReaction;
  boardSignature: string;
  updatedAt: Date;
}

export interface RoomComment {
  id: string;
  authorUid: string;
  authorName: string;
  text: string;
  lookId: string | null;
  createdAt: Date;
}

export interface RoomPreviewFixture {
  currentUser: {
    uid: string;
    displayName: string;
    email: string;
    photoUrl: string | null;
  };
  ownGarments: GarmentItem[];
  room: FittingRoom;
  hostedRooms: FittingRoom[];
  members: RoomMember[];
  rackItems: RoomGarmentSnapshot[];
  looks: RoomOutfitLook[];
  votes: RoomVote[];
  comments: RoomComment[];
}

const EXACT_CODE_RE = /^[A-HJ-NP-Z2-9]{6}$/;
const WEB_URI_RE = /\/app\/rooms\/([A-HJ-NP-Z2-9]{6})(?:[/?#]|$)/i;
const APP_URI_RE = /fitting-room\/([A-HJ-NP-Z2-9]{6})/i;
const HASH_OR_WORD_RE = /(?:^|[\s#:])([A-HJ-NP-Z2-9]{6})(?=$|[\s.,;!?/])/;

export function generateRoomCode(): string {
  const bytes = new Uint8Array(6);
  if (typeof globalThis.crypto !== 'undefined' && globalThis.crypto.getRandomValues) {
    globalThis.crypto.getRandomValues(bytes);
  } else {
    for (let i = 0; i < 6; i++) {
      bytes[i] = Math.floor(Math.random() * 256);
    }
  }
  let out = '';
  for (let i = 0; i < 6; i++) {
    out += ROOM_CODE_ALPHABET[bytes[i] % ROOM_CODE_ALPHABET.length];
  }
  return out;
}

export function isValidRoomCode(code: string): boolean {
  return EXACT_CODE_RE.test(code.trim().toUpperCase());
}

export function extractRoomCode(raw: string): string | null {
  const upper = raw.trim().toUpperCase();
  if (!upper) return null;
  if (EXACT_CODE_RE.test(upper)) return upper;

  const webMatch = WEB_URI_RE.exec(upper);
  if (webMatch) return webMatch[1];

  const appMatch = APP_URI_RE.exec(upper);
  if (appMatch) return appMatch[1];

  const wordMatch = HASH_OR_WORD_RE.exec(upper);
  if (wordMatch) return wordMatch[1];

  return null;
}

export function buildRoomInviteUrl(code: string, origin?: string): string {
  const cleanCode = code.trim().toUpperCase();
  const base =
    origin ??
    (typeof window !== 'undefined' && window.location?.origin
      ? window.location.origin
      : 'https://closetmind-9980c.web.app');
  return `${base.replace(/\/+$/, '')}/app/rooms/${cleanCode}`;
}

export function buildRoomInviteShareText(
  code: string,
  roomTitle: string,
  origin?: string,
): string {
  const cleanCode = code.trim().toUpperCase();
  const cleanTitle = roomTitle.trim() || 'Phòng thay đồ chung';
  const url = buildRoomInviteUrl(cleanCode, origin);
  return `Mời bạn vào "${cleanTitle}" trên ClosetMind!\nMã phòng: ${cleanCode}\nMở trực tiếp: ${url}`;
}

export function clampNumber(value: number, min: number, max: number): number {
  if (!Number.isFinite(value)) return min;
  return Math.min(max, Math.max(min, value));
}

export function defaultFramePosition(index: number): { x: number; y: number } {
  const safeIdx = Math.max(0, Math.trunc(index));
  return {
    x: 120 + (safeIdx % 3) * 356,
    y: 110 + Math.floor(safeIdx / 3) * 520,
  };
}

export function resolveSafeLookFrameOrigin(
  look: Pick<RoomOutfitLook, 'frameX' | 'frameY'>,
  index: number,
): { x: number; y: number } {
  const fallback = defaultFramePosition(index);
  if (look.frameX == null || look.frameY == null) {
    return fallback;
  }
  if (look.frameX < 10 && look.frameY < 10) {
    return fallback;
  }
  return { x: look.frameX, y: look.frameY };
}

export function getAiWingWidth(wingCount: number, isOpen: boolean): number {
  if (!isOpen || wingCount <= 0) return 0;
  return wingCount === 1
    ? 10 + AI_WING_SINGLE_WIDTH
    : 10 + Math.min(2, wingCount) * AI_WING_CARD_WIDTH + 28;
}

export function resolveNonOverlappingFrameOrigins(
  looks: readonly Pick<RoomOutfitLook, 'id' | 'frameX' | 'frameY'>[],
  openWingWidths: Readonly<Record<string, number>>,
  gap = 24,
): Record<string, { x: number; y: number }> {
  const maxFrameX = MOODBOARD_WIDTH - FRAME_WIDTH - 24;
  const entries = looks.map((look, index) => ({
    id: look.id,
    index,
    base: resolveSafeLookFrameOrigin(look, index),
  }));

  entries.sort((a, b) => a.base.x - b.base.x || a.base.y - b.base.y || a.index - b.index);

  const placed: Array<{ y: number; right: number }> = [];
  const result: Record<string, { x: number; y: number }> = {};

  for (const entry of entries) {
    let x = entry.base.x;
    const y = entry.base.y;

    for (;;) {
      const blocker = placed.find(
        (p) => Math.abs(y - p.y) < FRAME_TOTAL_HEIGHT - 16 && x < p.right + gap,
      );
      if (!blocker) break;
      const nextX = clampNumber(blocker.right + gap, 24, maxFrameX);
      if (nextX <= x) break;
      x = nextX;
    }

    result[entry.id] = { x, y };
    placed.push({
      y,
      right: x + FRAME_WIDTH + (openWingWidths[entry.id] ?? 0),
    });
  }

  return result;
}

export function nextFreeFramePosition(
  looks: readonly Pick<RoomOutfitLook, 'frameX' | 'frameY'>[],
): { x: number; y: number } {
  for (let slotIdx = 0; slotIdx < 16; slotIdx++) {
    const candidate = defaultFramePosition(slotIdx);
    const occupied = looks.some((look, idx) => {
      const fallback = defaultFramePosition(idx);
      const ex = look.frameX ?? fallback.x;
      const ey = look.frameY ?? fallback.y;
      return Math.abs(ex - candidate.x) < 120 && Math.abs(ey - candidate.y) < 120;
    });
    if (!occupied) {
      return {
        x: clampNumber(candidate.x, 24, 1660),
        y: clampNumber(candidate.y, 40, 920),
      };
    }
  }
  const fallback = defaultFramePosition(looks.length);
  return {
    x: clampNumber(fallback.x, 24, 1660),
    y: clampNumber(fallback.y, 40, 920),
  };
}

export function defaultFrameSlotFor(
  category: string,
  existing: readonly Pick<RoomGarmentSnapshot, 'category' | 'posX' | 'posY'>[] = [],
): { posX: number; posY: number; scale: number; zIndex: number } {
  const cat = category.trim().toLowerCase();
  switch (cat) {
    case 'top':
      return { posX: 0.5, posY: 0.27, scale: 1.0, zIndex: 2 };
    case 'outerwear': {
      const hasTop = existing.some((e) => e.category.trim().toLowerCase() === 'top');
      return hasTop
        ? { posX: 0.62, posY: 0.3, scale: 1.02, zIndex: 3 }
        : { posX: 0.5, posY: 0.28, scale: 1.0, zIndex: 3 };
    }
    case 'dress':
      return { posX: 0.5, posY: 0.46, scale: 1.15, zIndex: 2 };
    case 'bottom':
    case 'pants':
    case 'skirt':
      return { posX: 0.5, posY: 0.67, scale: 1.0, zIndex: 1 };
    case 'shoes':
      return { posX: 0.76, posY: 0.84, scale: 0.76, zIndex: 4 };
    default: {
      const x = 0.22;
      let y = 0.52;
      for (let attempt = 0; attempt < 3; attempt++) {
        const overlaps = existing.some((e) => {
          if (e.posX == null || e.posY == null) return false;
          return Math.abs(e.posX - x) < 0.08 && Math.abs(e.posY - y) < 0.08;
        });
        if (!overlaps) break;
        y = clampNumber(y + 0.06, 0.14, 0.86);
      }
      return { posX: x, posY: y, scale: 0.72, zIndex: 5 };
    }
  }
}

export function withDefaultFrameSlot(
  item: RoomGarmentSnapshot,
  existing: readonly RoomGarmentSnapshot[],
): RoomGarmentSnapshot {
  if (item.posX != null && item.posY != null) return item;
  const slot = defaultFrameSlotFor(item.category, existing);
  return {
    ...item,
    posX: slot.posX,
    posY: slot.posY,
    scale: item.scale ?? slot.scale,
    zIndex: item.zIndex ?? slot.zIndex,
  };
}

function isRoomCategoryConflict(incomingCat: string, existingCat: string): boolean {
  const inc = incomingCat.trim().toLowerCase();
  const ext = existingCat.trim().toLowerCase();
  switch (inc) {
    case 'top':
      return ext === 'top' || ext === 'dress';
    case 'pants':
    case 'skirt':
    case 'bottom':
      return ext === 'pants' || ext === 'skirt' || ext === 'bottom' || ext === 'dress';
    case 'dress':
      return (
        ext === 'dress' ||
        ext === 'top' ||
        ext === 'pants' ||
        ext === 'skirt' ||
        ext === 'bottom'
      );
    case 'outerwear':
      return ext === 'outerwear';
    default:
      return false;
  }
}

export function applyRoomLookSlotSelection(
  current: readonly RoomGarmentSnapshot[],
  incoming: RoomGarmentSnapshot,
  maxItems: number = MAX_LOOK_ITEMS,
): RoomGarmentSnapshot[] {
  const existingIdx = current.findIndex((item) => item.entryId === incoming.entryId);
  if (existingIdx !== -1) {
    return current.filter((_, idx) => idx !== existingIdx);
  }

  const next = current.filter(
    (item) => !isRoomCategoryConflict(incoming.category, item.category),
  );
  const slotted = withDefaultFrameSlot(incoming, next);
  next.push(slotted);

  if (next.length > maxItems) {
    return next.slice(next.length - maxItems);
  }
  return next;
}

export function computeLookSignature(items: readonly Pick<RoomGarmentSnapshot, 'entryId'>[]): string {
  if (items.length === 0) return '';
  return [...items.map((i) => i.entryId)].sort().join('|');
}

export function buildRoomTryOnCacheKey(
  personKey: string,
  entryIds: readonly string[],
): string {
  const sorted = [...entryIds].sort().join(',');
  const raw = `${personKey}|${sorted}|flat-lay`;
  return raw.length <= 200 ? raw : raw.slice(0, 200);
}

export function computeLookTryOnGarmentKey(
  items: readonly RoomGarmentSnapshot[],
): string {
  const ids = items
    .filter((i) => isRoomSnapshotTryOnSupported(i))
    .map((i) => i.entryId)
    .sort();
  return ids.join(',').slice(0, 290);
}

export function getLookTryOnResults(
  look: Pick<RoomOutfitLook, 'id' | 'items' | 'tryOnPreview'>,
  roomCache: readonly RoomTryOnResult[],
): RoomTryOnResult[] {
  const results: RoomTryOnResult[] = [];
  const seen = new Set<string>();
  const lookKey = computeLookTryOnGarmentKey(look.items);

  if (look.tryOnPreview) {
    seen.add(look.tryOnPreview.cacheKey);
    results.push(look.tryOnPreview);
  }

  for (const entry of roomCache) {
    if (seen.has(entry.cacheKey)) continue;
    if (
      entry.garmentEntryId === look.id ||
      (lookKey !== '' && entry.garmentEntryId === lookKey)
    ) {
      seen.add(entry.cacheKey);
      results.push(entry);
    }
  }

  return results;
}

export function isRoomSnapshotTryOnSupported(
  item: Pick<RoomGarmentSnapshot, 'category'>,
): boolean {
  return isTryOnClothingSupported({ category: item.category });
}

export function safeRoomDisplayName(rawName: string | null | undefined, fallback = 'Thành viên'): string {
  const trimmed = rawName?.trim() || fallback;
  return trimmed.slice(0, 60);
}

export function garmentToRoomSnapshot(
  item: GarmentItem,
  ownerUid: string,
  ownerName: string,
  addedAt: Date = new Date(),
): RoomGarmentSnapshot {
  return {
    entryId: `${ownerUid}_${item.id}`,
    garmentId: item.id,
    ownerUid,
    ownerName: safeRoomDisplayName(ownerName),
    name: item.name.trim().slice(0, 120) || 'Món đồ',
    category: item.category.trim().toLowerCase().slice(0, 40) || 'top',
    colors: item.colors.slice(0, 10),
    imageUrl: item.imageUrl && /^https?:\/\//i.test(item.imageUrl) ? item.imageUrl : null,
    localAssetPath: item.localAssetPath ? item.localAssetPath.slice(0, 200) : null,
    addedAt,
  };
}

export function snapshotToTempGarment(item: RoomGarmentSnapshot): GarmentItem {
  return {
    id: item.garmentId || item.entryId,
    name: item.name,
    category: item.category,
    subcategory: null,
    colors: item.colors,
    pattern: null,
    fit: null,
    formality: null,
    weatherWeight: null,
    details: [],
    styleTags: [],
    occasions: [],
    imageUrl: item.imageUrl,
    imagePublicId: null,
    localAssetPath: item.localAssetPath,
    isFavorite: false,
    isSample: false,
    wearCount: 0,
    lastWornAt: null,
    price: null,
    createdAt: item.addedAt,
    updatedAt: item.addedAt,
  };
}

export function resolveSnapshotImageUrl(
  item: Pick<RoomGarmentSnapshot, 'imageUrl' | 'localAssetPath'>,
): string | null {
  const safeRemote = cleanCloudinaryImageUrl(item.imageUrl);
  if (safeRemote) {
    return safeRemote;
  }
  const safeLocal = cleanLocalAssetPath(item.localAssetPath);
  if (safeLocal) {
    return `/${safeLocal}`;
  }
  return null;
}

// --- Strict Firestore serialization & deserialization ---

function readDate(raw: unknown): Date {
  if (raw instanceof Timestamp) return raw.toDate();
  if (raw instanceof Date) return raw;
  if (typeof raw === 'string') {
    const ms = Date.parse(raw);
    if (!Number.isNaN(ms)) return new Date(ms);
  }
  return new Date();
}

function readStringList(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  return raw
    .filter((v): v is string => typeof v === 'string')
    .map((v) => v.trim())
    .filter(Boolean)
    .slice(0, 10);
}

export function cleanCloudinaryImageUrl(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (trimmed.length === 0 || trimmed.length > 1000) return null;
  return /^https:\/\/res\.cloudinary\.com\/[^/\s]+\/.{1,950}$/i.test(trimmed)
    ? trimmed
    : null;
}

export function cleanLocalAssetPath(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim().replace(/^\/+/, '');
  if (!trimmed || trimmed.includes('\\') || trimmed.includes('..')) {
    return null;
  }
  return /^assets\/[a-zA-Z0-9_./-]{1,193}$/.test(trimmed) ? trimmed : null;
}

export function isOwnedRoomTryOnPublicId(
  publicId: string | null | undefined,
  uid: string,
): boolean {
  if (!publicId || !uid) return false;
  const trimmed = publicId.trim();
  if (!trimmed || trimmed.includes('..')) return false;
  if (!/^[A-Za-z0-9_/-]{1,256}$/.test(trimmed)) return false;
  return trimmed.startsWith(`closetmind/${uid}/tryon-results/`);
}

export function cleanHttpsUrl(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (trimmed.length < 12 || trimmed.length > 1000) return null;
  return /^https:\/\/[^\s]+$/.test(trimmed) ? trimmed : null;
}

export function toBoardItemMap(item: RoomGarmentSnapshot): Record<string, unknown> {
  const out: Record<string, unknown> = {
    entryId: item.entryId.slice(0, 160),
    garmentId: item.garmentId.slice(0, 120),
    ownerUid: item.ownerUid.slice(0, 128),
    ownerName: safeRoomDisplayName(item.ownerName),
    name: item.name.trim().slice(0, 120) || 'Món đồ',
    category: item.category.trim().toLowerCase().slice(0, 40) || 'top',
    colors: item.colors.slice(0, 10),
    imageUrl: cleanCloudinaryImageUrl(item.imageUrl),
    localAssetPath: cleanLocalAssetPath(item.localAssetPath),
  };

  if (typeof item.posX === 'number' && Number.isFinite(item.posX)) {
    out.posX = clampNumber(item.posX, 0, 2400);
  }
  if (typeof item.posY === 'number' && Number.isFinite(item.posY)) {
    out.posY = clampNumber(item.posY, 0, 1800);
  }
  if (typeof item.scale === 'number' && Number.isFinite(item.scale)) {
    out.scale = clampNumber(item.scale, 0.4, 2.0);
  }
  if (typeof item.zIndex === 'number' && Number.isFinite(item.zIndex)) {
    out.zIndex = Math.trunc(clampNumber(item.zIndex, 0, 100));
  }

  return out;
}

export function toRackItemMap(item: RoomGarmentSnapshot): Record<string, unknown> {
  return {
    entryId: item.entryId.slice(0, 160),
    garmentId: item.garmentId.slice(0, 120),
    ownerUid: item.ownerUid.slice(0, 128),
    ownerName: safeRoomDisplayName(item.ownerName),
    name: item.name.trim().slice(0, 120) || 'Món đồ',
    category: item.category.trim().toLowerCase().slice(0, 40) || 'top',
    colors: item.colors.slice(0, 10),
    imageUrl: cleanCloudinaryImageUrl(item.imageUrl),
    localAssetPath: cleanLocalAssetPath(item.localAssetPath),
    addedAt: Timestamp.fromDate(item.addedAt),
  };
}

export function snapshotFromMap(
  raw: Record<string, unknown>,
  docId?: string,
): RoomGarmentSnapshot {
  return {
    entryId: (typeof raw.entryId === 'string' ? raw.entryId.trim() : '') || docId || '',
    garmentId: typeof raw.garmentId === 'string' ? raw.garmentId.trim() : '',
    ownerUid: typeof raw.ownerUid === 'string' ? raw.ownerUid.trim() : '',
    ownerName: safeRoomDisplayName(typeof raw.ownerName === 'string' ? raw.ownerName : null),
    name: typeof raw.name === 'string' ? raw.name.trim() : '',
    category:
      typeof raw.category === 'string' ? raw.category.trim().toLowerCase() : 'top',
    colors: readStringList(raw.colors),
    imageUrl: cleanCloudinaryImageUrl(raw.imageUrl),
    localAssetPath: cleanLocalAssetPath(raw.localAssetPath),
    posX:
      typeof raw.posX === 'number' && Number.isFinite(raw.posX)
        ? clampNumber(raw.posX, 0, 2400)
        : undefined,
    posY:
      typeof raw.posY === 'number' && Number.isFinite(raw.posY)
        ? clampNumber(raw.posY, 0, 1800)
        : undefined,
    scale:
      typeof raw.scale === 'number' && Number.isFinite(raw.scale)
        ? clampNumber(raw.scale, 0.4, 2.0)
        : undefined,
    zIndex:
      typeof raw.zIndex === 'number' && Number.isFinite(raw.zIndex)
        ? Math.trunc(clampNumber(raw.zIndex, 0, 100))
        : undefined,
    addedAt: readDate(raw.addedAt),
  };
}

export function toTryOnResultMap(entry: RoomTryOnResult): Record<string, unknown> {
  return {
    cacheKey: entry.cacheKey.slice(0, 200),
    garmentEntryId: entry.garmentEntryId.slice(0, 300),
    garmentName: entry.garmentName.slice(0, 160),
    personMode: entry.personMode === 'personalPhoto' ? 'personalPhoto' : 'standardModel',
    modelPresetId: entry.modelPresetId ? entry.modelPresetId.slice(0, 40) : null,
    resultImageUrl: cleanCloudinaryImageUrl(entry.resultImageUrl) ?? '',
    resultPublicId: entry.resultPublicId ? entry.resultPublicId.slice(0, 256) : null,
    createdByUid: entry.createdByUid.slice(0, 128),
    createdAt: entry.rawCreatedAt ?? Timestamp.fromDate(entry.createdAt),
  };
}

export function tryOnResultFromMap(raw: Record<string, unknown>): RoomTryOnResult {
  return {
    cacheKey: typeof raw.cacheKey === 'string' ? raw.cacheKey.trim() : '',
    garmentEntryId: typeof raw.garmentEntryId === 'string' ? raw.garmentEntryId.trim() : '',
    garmentName: typeof raw.garmentName === 'string' ? raw.garmentName.trim() : '',
    personMode:
      raw.personMode === 'personalPhoto' ? 'personalPhoto' : 'standardModel',
    modelPresetId:
      typeof raw.modelPresetId === 'string' && raw.modelPresetId.trim()
        ? raw.modelPresetId.trim()
        : null,
    resultImageUrl: cleanCloudinaryImageUrl(raw.resultImageUrl) ?? '',
    resultPublicId:
      typeof raw.resultPublicId === 'string' && raw.resultPublicId.trim()
        ? raw.resultPublicId.trim()
        : null,
    createdByUid: typeof raw.createdByUid === 'string' ? raw.createdByUid.trim() : '',
    createdAt: readDate(raw.createdAt),
    rawCreatedAt: raw.createdAt instanceof Timestamp ? raw.createdAt : undefined,
  };
}

export function toLookMap(look: RoomOutfitLook): Record<string, unknown> {
  const out: Record<string, unknown> = {
    id: look.id.slice(0, 60),
    title: look.title.trim().slice(0, 40) || 'Bộ #1',
    authorUid: look.authorUid.slice(0, 128),
    authorName: safeRoomDisplayName(look.authorName),
    items: look.items.slice(0, MAX_LOOK_ITEMS).map(toBoardItemMap),
    tryOnPreview: look.tryOnPreview ? toTryOnResultMap(look.tryOnPreview) : null,
    createdAt: Timestamp.fromDate(look.createdAt),
    updatedAt: Timestamp.fromDate(look.updatedAt),
  };
  if (typeof look.frameX === 'number' && Number.isFinite(look.frameX)) {
    out.frameX = clampNumber(look.frameX, 0, 2400);
  }
  if (typeof look.frameY === 'number' && Number.isFinite(look.frameY)) {
    out.frameY = clampNumber(look.frameY, 0, 1800);
  }
  return out;
}

export function lookFromMap(docId: string, raw: Record<string, unknown>): RoomOutfitLook {
  const rawItems = Array.isArray(raw.items) ? raw.items : [];
  const items = rawItems
    .filter((e): e is Record<string, unknown> => Boolean(e && typeof e === 'object'))
    .map((e) => snapshotFromMap(e));

  const rawPreview =
    raw.tryOnPreview && typeof raw.tryOnPreview === 'object'
      ? (raw.tryOnPreview as Record<string, unknown>)
      : null;

  return {
    id: typeof raw.id === 'string' && raw.id.trim() ? raw.id.trim() : docId,
    title: typeof raw.title === 'string' && raw.title.trim() ? raw.title.trim() : 'Bộ #1',
    authorUid: typeof raw.authorUid === 'string' ? raw.authorUid.trim() : '',
    authorName: safeRoomDisplayName(
      typeof raw.authorName === 'string' ? raw.authorName : null,
    ),
    items,
    tryOnPreview: rawPreview ? tryOnResultFromMap(rawPreview) : null,
    frameX: typeof raw.frameX === 'number' ? raw.frameX : undefined,
    frameY: typeof raw.frameY === 'number' ? raw.frameY : undefined,
    createdAt: readDate(raw.createdAt),
    updatedAt: readDate(raw.updatedAt),
  };
}

export function toFittingRoomMap(room: FittingRoom): Record<string, unknown> {
  return {
    roomCode: room.roomCode,
    hostUid: room.hostUid.slice(0, 128),
    hostName: safeRoomDisplayName(room.hostName, 'Chủ phòng'),
    title: room.title.trim().slice(0, 80) || 'Phòng thay đồ chung',
    allowGuestContribute: room.allowGuestContribute,
    status: room.status === 'closed' ? 'closed' : 'open',
    boardItems: room.boardItems.slice(0, MAX_SCRATCHPAD_ITEMS).map(toBoardItemMap),
    tryOnPreview: room.tryOnPreview ? toTryOnResultMap(room.tryOnPreview) : null,
    tryOnCache: room.tryOnCache.slice(0, MAX_TRY_ON_CACHE).map(toTryOnResultMap),
    createdAt: Timestamp.fromDate(room.createdAt),
    updatedAt: Timestamp.fromDate(room.updatedAt),
  };
}

export function fittingRoomFromMap(docId: string, raw: Record<string, unknown>): FittingRoom {
  const rawBoard = Array.isArray(raw.boardItems) ? raw.boardItems : [];
  const boardItems = rawBoard
    .filter((e): e is Record<string, unknown> => Boolean(e && typeof e === 'object'))
    .map((e) => snapshotFromMap(e));

  const rawPreview =
    raw.tryOnPreview && typeof raw.tryOnPreview === 'object'
      ? (raw.tryOnPreview as Record<string, unknown>)
      : null;

  const rawCache = Array.isArray(raw.tryOnCache) ? raw.tryOnCache : [];
  const tryOnCache = rawCache
    .filter((e): e is Record<string, unknown> => Boolean(e && typeof e === 'object'))
    .map((e) => tryOnResultFromMap(e));

  return {
    roomCode:
      typeof raw.roomCode === 'string' && raw.roomCode.trim()
        ? raw.roomCode.trim().toUpperCase()
        : docId,
    hostUid: typeof raw.hostUid === 'string' ? raw.hostUid.trim() : '',
    hostName: safeRoomDisplayName(
      typeof raw.hostName === 'string' ? raw.hostName : null,
      'Chủ phòng',
    ),
    title:
      typeof raw.title === 'string' && raw.title.trim()
        ? raw.title.trim()
        : 'Phòng thay đồ chung',
    allowGuestContribute: raw.allowGuestContribute !== false,
    status: raw.status === 'closed' ? 'closed' : 'open',
    boardItems,
    tryOnPreview: rawPreview ? tryOnResultFromMap(rawPreview) : null,
    tryOnCache,
    createdAt: readDate(raw.createdAt),
    updatedAt: readDate(raw.updatedAt),
  };
}

export function toMemberMap(member: RoomMember): Record<string, unknown> {
  return {
    uid: member.uid.slice(0, 128),
    displayName: safeRoomDisplayName(member.displayName),
    photoUrl: cleanHttpsUrl(member.photoUrl),
    role: member.role === 'host' ? 'host' : 'guest',
    joinedAt: Timestamp.fromDate(member.joinedAt),
    lastActiveAt: Timestamp.fromDate(member.lastActiveAt),
  };
}

export function memberFromMap(docId: string, raw: Record<string, unknown>): RoomMember {
  return {
    uid: typeof raw.uid === 'string' && raw.uid.trim() ? raw.uid.trim() : docId,
    displayName: safeRoomDisplayName(
      typeof raw.displayName === 'string' ? raw.displayName : null,
    ),
    photoUrl: cleanHttpsUrl(raw.photoUrl),
    role: raw.role === 'host' ? 'host' : 'guest',
    joinedAt: readDate(raw.joinedAt),
    lastActiveAt: readDate(raw.lastActiveAt),
  };
}

export function toVoteMap(vote: RoomVote): Record<string, unknown> {
  return {
    lookId: vote.lookId.slice(0, 60),
    uid: vote.uid.slice(0, 128),
    displayName: safeRoomDisplayName(vote.displayName),
    reaction: vote.reaction === 'fire' ? 'fire' : 'heart',
    boardSignature: vote.boardSignature.slice(0, 600),
    updatedAt: Timestamp.fromDate(vote.updatedAt),
  };
}

export function voteFromMap(docId: string, raw: Record<string, unknown>): RoomVote {
  return {
    lookId: typeof raw.lookId === 'string' ? raw.lookId.trim() : '',
    uid: typeof raw.uid === 'string' && raw.uid.trim() ? raw.uid.trim() : docId,
    displayName: safeRoomDisplayName(
      typeof raw.displayName === 'string' ? raw.displayName : null,
    ),
    reaction: raw.reaction === 'fire' ? 'fire' : 'heart',
    boardSignature: typeof raw.boardSignature === 'string' ? raw.boardSignature : '',
    updatedAt: readDate(raw.updatedAt),
  };
}

export function commentFromMap(docId: string, raw: Record<string, unknown>): RoomComment {
  const rawLookId = typeof raw.lookId === 'string' ? raw.lookId.trim() : '';
  return {
    id: docId,
    authorUid: typeof raw.authorUid === 'string' ? raw.authorUid.trim() : '',
    authorName: safeRoomDisplayName(
      typeof raw.authorName === 'string' ? raw.authorName : null,
    ),
    text: typeof raw.text === 'string' ? raw.text.trim() : '',
    lookId: rawLookId || null,
    createdAt: readDate(raw.createdAt),
  };
}

// --- Preview fixture for /dev/room-preview & Playwright E2E ---

export function buildPreviewFittingRoomFixture(
  sampleGarments: readonly GarmentItem[],
): RoomPreviewFixture {
  const now = new Date();
  const hostUid = 'preview-host-minhanh';
  const hostName = 'Minh Anh';
  const guestUid = 'preview-guest-baotram';
  const guestName = 'Bảo Trâm';

  const findByCat = (cat: string, idx = 0) =>
    sampleGarments.filter((g) => g.category === cat)[idx] ?? sampleGarments[idx] ?? sampleGarments[0];

  const top1 = garmentToRoomSnapshot(findByCat('top', 0), hostUid, hostName, now);
  const pants1 = garmentToRoomSnapshot(findByCat('pants', 0), hostUid, hostName, now);
  const shoes1 = garmentToRoomSnapshot(findByCat('shoes', 0), hostUid, hostName, now);
  const dress2 = garmentToRoomSnapshot(findByCat('dress', 0), guestUid, guestName, now);
  const outer2 = garmentToRoomSnapshot(findByCat('outerwear', 0), hostUid, hostName, now);
  const scratch1 = garmentToRoomSnapshot(findByCat('top', 1), hostUid, hostName, now);

  const look1Items = [
    withDefaultFrameSlot(top1, []),
    withDefaultFrameSlot(pants1, [top1]),
    withDefaultFrameSlot(shoes1, [top1, pants1]),
  ];
  const look2Items = [
    withDefaultFrameSlot(dress2, []),
    withDefaultFrameSlot(outer2, [dress2]),
  ];
  const scratchItem: RoomGarmentSnapshot = {
    ...scratch1,
    posX: 250,
    posY: 675,
    scale: 1,
    zIndex: 2,
  };

  const look1: RoomOutfitLook = {
    id: 'look_1',
    title: 'Bộ #1',
    authorUid: hostUid,
    authorName: hostName,
    items: look1Items,
    tryOnPreview: null,
    frameX: 120,
    frameY: 110,
    createdAt: now,
    updatedAt: now,
  };

  const look2: RoomOutfitLook = {
    id: 'look_2',
    title: 'Bộ #2',
    authorUid: guestUid,
    authorName: guestName,
    items: look2Items,
    tryOnPreview: null,
    frameX: 476,
    frameY: 110,
    createdAt: new Date(now.getTime() + 1000),
    updatedAt: new Date(now.getTime() + 1000),
  };

  const room: FittingRoom = {
    roomCode: 'ATEL26',
    hostUid,
    hostName,
    title: 'Phối đồ cà phê cuối tuần',
    allowGuestContribute: true,
    status: 'open',
    boardItems: [scratchItem],
    tryOnPreview: null,
    tryOnCache: [],
    activeLookCount: 2,
    totalGarmentCount: 6,
    createdAt: now,
    updatedAt: now,
  };

  const secondRoom: FittingRoom = {
    roomCode: 'DALA26',
    hostUid,
    hostName,
    title: 'Chọn đồ đi Đà Lạt',
    allowGuestContribute: true,
    status: 'open',
    boardItems: [],
    tryOnPreview: null,
    tryOnCache: [],
    activeLookCount: 1,
    totalGarmentCount: 3,
    createdAt: new Date(now.getTime() - 3600_000),
    updatedAt: new Date(now.getTime() - 3600_000),
  };

  return {
    currentUser: {
      uid: hostUid,
      displayName: hostName,
      email: 'minhanh@closetmind.app',
      photoUrl: null,
    },
    ownGarments: [...sampleGarments],
    room,
    hostedRooms: [room, secondRoom],
    members: [
      {
        uid: hostUid,
        displayName: hostName,
        photoUrl: null,
        role: 'host',
        joinedAt: now,
        lastActiveAt: now,
      },
      {
        uid: guestUid,
        displayName: guestName,
        photoUrl: null,
        role: 'guest',
        joinedAt: now,
        lastActiveAt: now,
      },
    ],
    rackItems: [...look1Items, ...look2Items, scratchItem].map((item) => ({
      ...item,
      posX: undefined,
      posY: undefined,
      scale: undefined,
      zIndex: undefined,
    })),
    looks: [look1, look2],
    votes: [
      {
        lookId: 'look_1',
        uid: guestUid,
        displayName: guestName,
        reaction: 'heart',
        boardSignature: computeLookSignature(look1Items),
        updatedAt: now,
      },
    ],
    comments: [
      {
        id: 'comment_2',
        authorUid: guestUid,
        authorName: guestName,
        text: 'Bộ #1 đi với giày trắng nhìn rất gọn và sáng da nè!',
        lookId: 'look_1',
        createdAt: new Date(now.getTime() - 120_000),
      },
      {
        id: 'comment_1',
        authorUid: hostUid,
        authorName: hostName,
        text: 'Mọi người xem giúp mình chọn bộ đi cà phê chiều nay nhé.',
        lookId: null,
        createdAt: new Date(now.getTime() - 300_000),
      },
    ],
  };
}
