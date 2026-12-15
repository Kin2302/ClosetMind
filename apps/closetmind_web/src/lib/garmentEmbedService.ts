import {
  isEmbeddableCategory,
  isValidEmbedScale,
  sanitizeEnLabel,
  sanitizeLifeTags,
  type GarmentEmbeddingPatch,
} from '../data/fashionAiModels';
import type { GarmentItem } from '../data/sampleGarments';
import { updateGarmentEmbedding } from '../data/wardrobeRepo';
import { apiRequestJson } from './apiClient';

export interface GarmentSemanticSnapshot {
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
}

interface BackendGarmentEmbedResponse {
  itemId?: string;
  skipped?: boolean;
  enLabel?: string | null;
  lifeTags?: string[] | null;
  embeddingInt8Base64?: string | null;
  scale?: number | null;
  dim?: number | null;
  modelVersion?: string | null;
  embedMode?: string | null;
}

const CLOUDINARY_HTTPS_RE = /^https:\/\/res\.cloudinary\.com\/[^/\s]+\/.{1,950}$/i;
const embedGeneration = new Map<string, number>();

function normalizeList(items: readonly string[]): string[] {
  return [...new Set(items.map((x) => x.trim().toLowerCase()).filter(Boolean))].sort();
}

function sameList(a: readonly string[], b: readonly string[]): boolean {
  const left = normalizeList(a);
  const right = normalizeList(b);
  if (left.length !== right.length) return false;
  return left.every((val, i) => val === right[i]);
}

function normStr(val: string | null | undefined): string {
  return (val ?? '').trim().toLowerCase();
}

export function hasSemanticGarmentChanged(
  a: GarmentSemanticSnapshot,
  b: GarmentSemanticSnapshot,
): boolean {
  return (
    normStr(a.name) !== normStr(b.name) ||
    normStr(a.category) !== normStr(b.category) ||
    normStr(a.subcategory) !== normStr(b.subcategory) ||
    normStr(a.pattern) !== normStr(b.pattern) ||
    normStr(a.fit) !== normStr(b.fit) ||
    normStr(a.formality) !== normStr(b.formality) ||
    normStr(a.weatherWeight) !== normStr(b.weatherWeight) ||
    !sameList(a.colors, b.colors) ||
    !sameList(a.details, b.details) ||
    !sameList(a.styleTags, b.styleTags)
  );
}

export function shouldReembedGarment(
  previous: GarmentItem,
  next: GarmentSemanticSnapshot,
  opts: { replaceImage: boolean },
): boolean {
  if (previous.isSample || !isEmbeddableCategory(next.category)) {
    return false;
  }
  if (opts.replaceImage) return true;
  if (!previous.embeddingInt8Base64 || !isValidEmbedScale(previous.scale)) {
    return true;
  }
  return hasSemanticGarmentChanged(previous, next);
}

export function cancelPendingGarmentEmbed(garmentId: string): void {
  embedGeneration.set(garmentId, (embedGeneration.get(garmentId) ?? 0) + 1);
}

export async function triggerBackgroundGarmentEmbed(params: {
  uid: string;
  garmentId: string;
  isSample?: boolean;
  isPreview?: boolean;
  snapshot: GarmentSemanticSnapshot;
  imageUrl: string | null;
  enLabel?: string | null;
  lifeTags?: string[] | null;
  refreshMetadata: boolean;
  apiPost?: (path: string, body: unknown) => Promise<BackendGarmentEmbedResponse>;
  savePatch?: (uid: string, garmentId: string, patch: GarmentEmbeddingPatch) => Promise<void>;
}): Promise<void> {
  const {
    uid,
    garmentId,
    isSample = false,
    isPreview = false,
    snapshot,
    imageUrl,
    enLabel,
    lifeTags,
    refreshMetadata,
    apiPost = (path, body) =>
      apiRequestJson<BackendGarmentEmbedResponse>(path, { method: 'POST', body }),
    savePatch = updateGarmentEmbedding,
  } = params;

  if (isPreview || isSample || !isEmbeddableCategory(snapshot.category)) {
    return;
  }

  const token = (embedGeneration.get(garmentId) ?? 0) + 1;
  embedGeneration.set(garmentId, token);

  const safeImageUrl =
    typeof imageUrl === 'string' && CLOUDINARY_HTTPS_RE.test(imageUrl.trim())
      ? imageUrl.trim()
      : null;

  const cleanEnLabel = sanitizeEnLabel(enLabel);
  const cleanLifeTags = lifeTags && lifeTags.length > 0 ? sanitizeLifeTags(lifeTags) : null;

  try {
    const res = await apiPost('/api/garments/embed', {
      itemId: garmentId,
      name: snapshot.name.trim().slice(0, 120),
      category: snapshot.category.trim().toLowerCase(),
      subcategory: snapshot.subcategory?.trim().slice(0, 60) || null,
      colors: snapshot.colors.slice(0, 5),
      pattern: snapshot.pattern,
      fit: snapshot.fit,
      formality: snapshot.formality,
      weatherWeight: snapshot.weatherWeight,
      details: snapshot.details.slice(0, 6),
      styleTags: snapshot.styleTags.slice(0, 5),
      imageUrl: safeImageUrl,
      enLabel: cleanEnLabel,
      lifeTags: cleanLifeTags && cleanLifeTags.length > 0 ? cleanLifeTags : null,
      refreshMetadata,
    });

    if (embedGeneration.get(garmentId) !== token) {
      return;
    }

    if (
      res.skipped ||
      typeof res.embeddingInt8Base64 !== 'string' ||
      res.embeddingInt8Base64.length === 0 ||
      !isValidEmbedScale(res.scale)
    ) {
      return;
    }

    const modelVersion =
      typeof res.modelVersion === 'string' && res.modelVersion.trim().length > 0
        ? res.modelVersion.trim().slice(0, 120)
        : null;

    await savePatch(uid, garmentId, {
      enLabel: sanitizeEnLabel(res.enLabel) ?? cleanEnLabel,
      lifeTags: res.lifeTags ? sanitizeLifeTags(res.lifeTags) : cleanLifeTags,
      embeddingInt8Base64: res.embeddingInt8Base64.slice(0, 2048),
      scale: res.scale,
      embeddingModelVersion: modelVersion,
    });
  } catch (err) {
    if (import.meta.env.DEV) {
      console.warn('[garmentEmbedService] background embed skipped/failed', err);
    }
  }
}
