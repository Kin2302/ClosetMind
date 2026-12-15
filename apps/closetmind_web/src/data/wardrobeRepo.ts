import {
  addDoc,
  collection,
  deleteDoc,
  doc,
  getDocs,
  increment,
  onSnapshot,
  orderBy,
  query,
  serverTimestamp,
  Timestamp,
  updateDoc,
  where,
  writeBatch,
  type Unsubscribe,
} from 'firebase/firestore';
import { firestoreDb } from '../lib/firebase';
import {
  isEmbeddableCategory,
  isValidEmbedScale,
  sanitizeEnLabel,
  sanitizeLifeTags,
  type GarmentEmbeddingPatch,
} from './fashionAiModels';
import { ALL_CATEGORY, colorLabel } from './wardrobeCatalog';
import {
  buildSampleGarments,
  type GarmentItem,
  type SampleWardrobePack,
} from './sampleGarments';

export const ALLOWED_FIRESTORE_GARMENT_KEYS = [
  'name',
  'category',
  'subcategory',
  'colors',
  'pattern',
  'fit',
  'formality',
  'weatherWeight',
  'details',
  'styleTags',
  'occasions',
  'imageUrl',
  'imagePublicId',
  'localAssetPath',
  'isFavorite',
  'isSample',
  'wearCount',
  'lastWornAt',
  'price',
  'enLabel',
  'lifeTags',
  'embeddingInt8Base64',
  'scale',
  'embeddingModelVersion',
  'createdAt',
  'updatedAt',
] as const;

export function toFirestoreGarmentPayload(item: GarmentItem): Record<string, unknown> {
  const cleanEnLabel = sanitizeEnLabel(item.enLabel);
  const cleanLifeTags = sanitizeLifeTags(item.lifeTags);
  const canEmbed = isEmbeddableCategory(item.category);
  const hasValidVec =
    canEmbed &&
    typeof item.embeddingInt8Base64 === 'string' &&
    item.embeddingInt8Base64.length > 0 &&
    item.embeddingInt8Base64.length <= 2048 &&
    isValidEmbedScale(item.scale);
  const cleanVersion =
    typeof item.embeddingModelVersion === 'string' && item.embeddingModelVersion.trim().length > 0
      ? item.embeddingModelVersion.trim().slice(0, 120)
      : null;

  return {
    name: item.name,
    category: item.category,
    subcategory: item.subcategory,
    colors: item.colors,
    pattern: item.pattern,
    fit: item.fit,
    formality: item.formality,
    weatherWeight: item.weatherWeight,
    details: item.details,
    styleTags: item.styleTags,
    occasions: item.occasions,
    imageUrl: item.imageUrl,
    imagePublicId: item.imagePublicId,
    localAssetPath: item.localAssetPath,
    isFavorite: item.isFavorite,
    isSample: item.isSample,
    wearCount: item.wearCount,
    lastWornAt: item.lastWornAt ? Timestamp.fromDate(item.lastWornAt) : null,
    price: item.price,
    ...(cleanEnLabel ? { enLabel: cleanEnLabel } : {}),
    ...(cleanLifeTags.length > 0 ? { lifeTags: cleanLifeTags } : {}),
    ...(hasValidVec
      ? {
          embeddingInt8Base64: item.embeddingInt8Base64,
          scale: item.scale,
          ...(cleanVersion ? { embeddingModelVersion: cleanVersion } : {}),
        }
      : {}),
    createdAt: Timestamp.fromDate(item.createdAt),
    updatedAt: Timestamp.fromDate(item.updatedAt),
  };
}

function readStringList(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  return raw
    .filter((v): v is string => typeof v === 'string')
    .map((v) => v.trim())
    .filter((v) => v.length > 0);
}

function readDateTime(raw: unknown): Date | null {
  if (!raw) return null;
  if (raw instanceof Timestamp) return raw.toDate();
  if (raw instanceof Date) return raw;
  if (typeof raw === 'string') {
    const parsed = Date.parse(raw);
    return Number.isNaN(parsed) ? null : new Date(parsed);
  }
  return null;
}

export function garmentFromFirestore(id: string, data: Record<string, unknown>): GarmentItem {
  const now = new Date();
  return {
    id,
    name: typeof data.name === 'string' ? data.name.trim() : '',
    category:
      typeof data.category === 'string' ? data.category.trim().toLowerCase() : 'unknown',
    subcategory: typeof data.subcategory === 'string' ? data.subcategory.trim() : null,
    colors: readStringList(data.colors),
    pattern: typeof data.pattern === 'string' ? data.pattern.trim().toLowerCase() : null,
    fit: typeof data.fit === 'string' ? data.fit.trim().toLowerCase() : null,
    formality: typeof data.formality === 'string' ? data.formality.trim().toLowerCase() : null,
    weatherWeight:
      typeof data.weatherWeight === 'string' ? data.weatherWeight.trim().toLowerCase() : null,
    details: readStringList(data.details),
    styleTags: readStringList(data.styleTags),
    occasions: readStringList(data.occasions),
    imageUrl: typeof data.imageUrl === 'string' ? data.imageUrl : null,
    imagePublicId: typeof data.imagePublicId === 'string' ? data.imagePublicId : null,
    localAssetPath: typeof data.localAssetPath === 'string' ? data.localAssetPath : null,
    isFavorite: data.isFavorite === true,
    isSample: data.isSample === true,
    wearCount: typeof data.wearCount === 'number' ? Math.trunc(data.wearCount) : 0,
    lastWornAt: readDateTime(data.lastWornAt),
    price: typeof data.price === 'number' ? Math.trunc(data.price) : null,
    enLabel: sanitizeEnLabel(data.enLabel),
    lifeTags: Array.isArray(data.lifeTags) ? sanitizeLifeTags(data.lifeTags) : null,
    embeddingInt8Base64:
      typeof data.embeddingInt8Base64 === 'string' && data.embeddingInt8Base64.length <= 2048
        ? data.embeddingInt8Base64
        : null,
    scale: isValidEmbedScale(data.scale) ? data.scale : null,
    embeddingModelVersion:
      typeof data.embeddingModelVersion === 'string' && data.embeddingModelVersion.trim().length > 0
        ? data.embeddingModelVersion.trim().slice(0, 120)
        : null,
    createdAt: readDateTime(data.createdAt) ?? now,
    updatedAt: readDateTime(data.updatedAt) ?? now,
  };
}

export function resolveGarmentImageUrl(item: Pick<GarmentItem, 'imageUrl' | 'localAssetPath'>): string | null {
  if (item.imageUrl) {
    const trimmed = item.imageUrl.trim();
    if (/^https:\/\/res\.cloudinary\.com\/[^/\s]+\/.{1,950}$/i.test(trimmed)) {
      return trimmed;
    }
  }
  if (item.localAssetPath) {
    const clean = item.localAssetPath.trim().replace(/^\/+/, '');
    if (
      clean.length > 0 &&
      !clean.includes('\\') &&
      !clean.includes('..') &&
      /^assets\/[a-zA-Z0-9_./-]{1,193}$/.test(clean)
    ) {
      return `/${clean}`;
    }
  }
  return null;
}

export function filterGarments(
  items: readonly GarmentItem[],
  category: string,
  searchQuery: string,
): GarmentItem[] {
  const normalizedQuery = searchQuery.trim().toLowerCase();
  return items.filter((item) => {
    if (category !== ALL_CATEGORY && item.category !== category) {
      return false;
    }
    if (!normalizedQuery) return true;

    const haystack = [
      item.name,
      item.subcategory ?? '',
      ...item.colors,
      ...item.colors.map(colorLabel),
      ...item.styleTags,
      ...item.details,
    ]
      .join(' ')
      .toLowerCase();

    return haystack.includes(normalizedQuery);
  });
}

function garmentsCollection(uid: string) {
  if (!firestoreDb) {
    throw new Error('Firebase Firestore chưa được cấu hình.');
  }
  return collection(firestoreDb, 'users', uid, 'garments');
}

export function watchGarments(
  uid: string,
  onData: (items: GarmentItem[]) => void,
  onError: (err: Error) => void,
): Unsubscribe {
  const q = query(garmentsCollection(uid), orderBy('createdAt', 'desc'));
  return onSnapshot(
    q,
    (snapshot) => {
      const parsed = snapshot.docs.map((d) =>
        garmentFromFirestore(d.id, d.data() as Record<string, unknown>),
      );
      onData(parsed);
    },
    (err) => {
      onError(err);
    },
  );
}

export async function seedSampleGarments(
  uid: string,
  pack: SampleWardrobePack = 'women',
): Promise<void> {
  if (!firestoreDb) {
    throw new Error('Firebase Firestore chưa được cấu hình.');
  }
  const col = garmentsCollection(uid);
  const existingSnapshot = await getDocs(query(col, where('isSample', '==', true)));
  const samples = buildSampleGarments(pack);
  const nextIds = new Set(samples.map((item) => item.id));

  const batch = writeBatch(firestoreDb);
  existingSnapshot.forEach((docSnap) => {
    if (!nextIds.has(docSnap.id)) {
      batch.delete(docSnap.ref);
    }
  });
  for (const item of samples) {
    batch.set(doc(col, item.id), toFirestoreGarmentPayload(item));
  }
  await batch.commit();
}

export async function clearSampleGarments(uid: string): Promise<void> {
  if (!firestoreDb) {
    throw new Error('Firebase Firestore chưa được cấu hình.');
  }
  const col = garmentsCollection(uid);
  const snapshot = await getDocs(query(col, where('isSample', '==', true)));
  if (snapshot.empty) return;

  const batch = writeBatch(firestoreDb);
  snapshot.forEach((docSnap) => {
    batch.delete(docSnap.ref);
  });
  await batch.commit();
}

export function buildFavoriteUpdatePayload(nextIsFavorite: boolean) {
  return {
    isFavorite: nextIsFavorite,
    updatedAt: serverTimestamp(),
  };
}

export function buildWornTodayUpdatePayload() {
  return {
    wearCount: increment(1),
    lastWornAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  };
}

export interface GarmentFormInput {
  name: string;
  category: string;
  subcategory: string | null;
  colors: string[];
  pattern: string | null;
  fit: string | null;
  formality: string | null;
  weatherWeight: string | null;
  details: string[];
  styleTags: string[];
  occasions: string[];
  price: number | null;
  imageUrl?: string | null;
  imagePublicId?: string | null;
  localAssetPath?: string | null;
  enLabel?: string | null;
  lifeTags?: string[] | null;
}

function cleanOptionalString(raw: string | null | undefined, maxLen: number): string | null {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  return trimmed.slice(0, maxLen);
}

function cleanStringList(raw: readonly string[], maxItems: number, maxLen = 60): string[] {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const item of raw) {
    if (typeof item !== 'string') continue;
    const trimmed = item.trim().slice(0, maxLen);
    if (!trimmed) continue;
    const key = trimmed.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(trimmed);
    if (out.length >= maxItems) break;
  }
  return out;
}

export function normalizeGarmentInput(input: GarmentFormInput): GarmentFormInput {
  const name = input.name.trim();
  if (!name) {
    throw new Error('Vui lòng nhập tên món đồ.');
  }
  if (name.length > 120) {
    throw new Error('Tên món đồ tối đa 120 ký tự.');
  }

  const category = (input.category || 'top').trim().toLowerCase().slice(0, 40) || 'top';

  let price: number | null = null;
  if (input.price != null) {
    if (!Number.isFinite(input.price) || input.price < 0 || input.price > 1_000_000_000) {
      throw new Error('Giá mua không hợp lệ (từ 0 đến 1.000.000.000 ₫).');
    }
    price = Math.trunc(input.price);
  }

  let imageUrl = cleanOptionalString(input.imageUrl, 1000);
  if (imageUrl && !/^https?:\/\//i.test(imageUrl)) {
    imageUrl = null;
  }

  return {
    name,
    category,
    subcategory: cleanOptionalString(input.subcategory, 60),
    colors: cleanStringList(input.colors, 10, 32).map((c) => c.toLowerCase()),
    pattern: cleanOptionalString(input.pattern, 40)?.toLowerCase() ?? null,
    fit: cleanOptionalString(input.fit, 40)?.toLowerCase() ?? null,
    formality: cleanOptionalString(input.formality, 40)?.toLowerCase() ?? null,
    weatherWeight: cleanOptionalString(input.weatherWeight, 40)?.toLowerCase() ?? null,
    details: cleanStringList(input.details, 20, 60),
    styleTags: cleanStringList(input.styleTags, 20, 40),
    occasions: cleanStringList(input.occasions, 20, 40).map((o) => o.toLowerCase()),
    price,
    imageUrl,
    imagePublicId: cleanOptionalString(input.imagePublicId, 200),
    localAssetPath: cleanOptionalString(input.localAssetPath, 200),
    enLabel: sanitizeEnLabel(input.enLabel),
    lifeTags: Array.isArray(input.lifeTags) ? sanitizeLifeTags(input.lifeTags) : null,
  };
}

export function buildCreateGarmentPayload(input: GarmentFormInput): Record<string, unknown> {
  const normalized = normalizeGarmentInput(input);
  const payload: Record<string, unknown> = {
    name: normalized.name,
    category: normalized.category,
    subcategory: normalized.subcategory,
    colors: normalized.colors,
    pattern: normalized.pattern,
    fit: normalized.fit,
    formality: normalized.formality,
    weatherWeight: normalized.weatherWeight,
    details: normalized.details,
    styleTags: normalized.styleTags,
    occasions: normalized.occasions,
    imageUrl: normalized.imageUrl ?? null,
    imagePublicId: normalized.imagePublicId ?? null,
    localAssetPath: null,
    isFavorite: false,
    isSample: false,
    wearCount: 0,
    lastWornAt: null,
    price: normalized.price,
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  };

  if (isEmbeddableCategory(normalized.category)) {
    if (normalized.enLabel) payload.enLabel = normalized.enLabel;
    if (normalized.lifeTags && normalized.lifeTags.length > 0) {
      payload.lifeTags = normalized.lifeTags;
    }
  }

  return payload;
}

export function buildUpdateGarmentPayload(
  input: GarmentFormInput,
  opts?: {
    replaceImage?: boolean;
    clearEmbedding?: boolean;
    updateHiddenMetadata?: boolean;
  },
): Record<string, unknown> {
  const normalized = normalizeGarmentInput(input);
  const payload: Record<string, unknown> = {
    name: normalized.name,
    category: normalized.category,
    subcategory: normalized.subcategory,
    colors: normalized.colors,
    pattern: normalized.pattern,
    fit: normalized.fit,
    formality: normalized.formality,
    weatherWeight: normalized.weatherWeight,
    details: normalized.details,
    styleTags: normalized.styleTags,
    occasions: normalized.occasions,
    price: normalized.price,
    updatedAt: serverTimestamp(),
  };

  if (opts?.replaceImage) {
    payload.imageUrl = normalized.imageUrl ?? null;
    payload.imagePublicId = normalized.imagePublicId ?? null;
    payload.localAssetPath = null;
  }

  if (opts?.clearEmbedding) {
    payload.enLabel = null;
    payload.lifeTags = null;
    payload.embeddingInt8Base64 = null;
    payload.scale = null;
    payload.embeddingModelVersion = null;
  } else if (opts?.updateHiddenMetadata && isEmbeddableCategory(normalized.category)) {
    payload.enLabel = normalized.enLabel ?? null;
    payload.lifeTags =
      normalized.lifeTags && normalized.lifeTags.length > 0 ? normalized.lifeTags : null;
    payload.embeddingInt8Base64 = null;
    payload.scale = null;
    payload.embeddingModelVersion = null;
  }

  return payload;
}

export function buildGarmentEmbeddingUpdatePayload(
  patch: GarmentEmbeddingPatch,
): Record<string, unknown> {
  const cleanScale = isValidEmbedScale(patch.scale) ? patch.scale : null;
  const cleanVec =
    typeof patch.embeddingInt8Base64 === 'string' &&
    patch.embeddingInt8Base64.length > 0 &&
    patch.embeddingInt8Base64.length <= 2048
      ? patch.embeddingInt8Base64
      : null;
  const cleanVersion =
    typeof patch.embeddingModelVersion === 'string' &&
    patch.embeddingModelVersion.trim().length > 0
      ? patch.embeddingModelVersion.trim().slice(0, 120)
      : null;

  return {
    enLabel: sanitizeEnLabel(patch.enLabel),
    lifeTags: patch.lifeTags ? sanitizeLifeTags(patch.lifeTags) : null,
    embeddingInt8Base64: cleanVec,
    scale: cleanScale,
    embeddingModelVersion: cleanVersion,
    updatedAt: serverTimestamp(),
  };
}

export async function updateGarmentEmbedding(
  uid: string,
  garmentId: string,
  patch: GarmentEmbeddingPatch,
): Promise<void> {
  const ref = doc(garmentsCollection(uid), garmentId);
  await updateDoc(ref, buildGarmentEmbeddingUpdatePayload(patch));
}

export async function createGarment(uid: string, input: GarmentFormInput): Promise<string> {
  const ref = await addDoc(garmentsCollection(uid), buildCreateGarmentPayload(input));
  return ref.id;
}

export async function updateGarment(
  uid: string,
  garmentId: string,
  input: GarmentFormInput,
  opts?: {
    replaceImage?: boolean;
    clearEmbedding?: boolean;
    updateHiddenMetadata?: boolean;
  },
): Promise<void> {
  const ref = doc(garmentsCollection(uid), garmentId);
  await updateDoc(ref, buildUpdateGarmentPayload(input, opts));
}

export async function deleteGarment(uid: string, garmentId: string): Promise<void> {
  const ref = doc(garmentsCollection(uid), garmentId);
  await deleteDoc(ref);
}

export async function toggleGarmentFavorite(
  uid: string,
  garmentId: string,
  nextIsFavorite: boolean,
): Promise<void> {
  const ref = doc(garmentsCollection(uid), garmentId);
  await updateDoc(ref, buildFavoriteUpdatePayload(nextIsFavorite));
}

export async function markGarmentWornToday(
  uid: string,
  garmentId: string,
): Promise<void> {
  const ref = doc(garmentsCollection(uid), garmentId);
  await updateDoc(ref, buildWornTodayUpdatePayload());
}
