export const CANONICAL_LIFE_TAGS = [
  'mini_short',
  'midi_maxi',
  'cropped_or_open',
  'sheer_delicate',
  'modest_covered',
  'structured_tailored',
  'lounge_street_hoodie',
  'active_sportswear',
  'dressy_statement',
  'easy_layering',
  'rain_friendly',
  'rain_sensitive',
  'breathable_hot',
  'wind_cold_shield',
  'sun_uv_shield',
  'walkable_comfort',
  'high_heels',
  'open_toe_beach',
  'closed_toe_formal',
  'menswear',
  'womenswear',
  'unisex',
] as const;

const LIFE_TAG_SET = new Set<string>(CANONICAL_LIFE_TAGS);

export type FashionAiStatus =
  | 'ok'
  | 'soft_relaxed'
  | 'exhausted'
  | 'insufficient_wardrobe'
  | 'session_limit_reached';

export interface MissingItemAlert {
  targetCategory: string;
  reason: string;
  suggestedQueryEn: string;
}

export interface GarmentEmbeddingPatch {
  enLabel: string | null;
  lifeTags: string[] | null;
  embeddingInt8Base64: string | null;
  scale: number | null;
  embeddingModelVersion: string | null;
}

export function isEmbeddableCategory(category: string): boolean {
  const normalized = category.trim().toLowerCase();
  return normalized !== 'accessory' && normalized !== 'unknown' && normalized.length > 0;
}

export function isValidEmbedScale(raw: unknown): raw is number {
  return typeof raw === 'number' && Number.isFinite(raw) && raw > 0 && raw <= 1000;
}

export function sanitizeEnLabel(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  return trimmed.slice(0, 400);
}

export function sanitizeLifeTags(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  const seen = new Set<string>();
  const out: string[] = [];
  for (const item of raw) {
    if (typeof item !== 'string') continue;
    const tag = item.trim().toLowerCase();
    if (!tag || !LIFE_TAG_SET.has(tag) || seen.has(tag)) continue;
    seen.add(tag);
    out.push(tag);
    if (out.length >= 22) break;
  }
  return out;
}

export function parseUnderstood(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  const seen = new Set<string>();
  const out: string[] = [];
  for (const item of raw) {
    if (typeof item !== 'string') continue;
    const clean = item.trim();
    if (!clean) continue;
    const key = clean.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(clean.slice(0, 80));
    if (out.length >= 6) break;
  }
  return out;
}

export function parseMissingItems(raw: unknown): MissingItemAlert[] {
  if (!Array.isArray(raw)) return [];
  const out: MissingItemAlert[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== 'object') continue;
    const rec = entry as Record<string, unknown>;
    const targetCategory =
      typeof rec.targetCategory === 'string' ? rec.targetCategory.trim().toLowerCase() : '';
    const reason = typeof rec.reason === 'string' ? rec.reason.trim() : '';
    const suggestedQueryEn =
      typeof rec.suggestedQueryEn === 'string' ? rec.suggestedQueryEn.trim() : '';
    if (!targetCategory || !reason) continue;
    out.push({
      targetCategory,
      reason,
      suggestedQueryEn,
    });
    if (out.length >= 6) break;
  }
  return out;
}

export function isExhaustedStatus(status: unknown): boolean {
  return status === 'exhausted' || status === 'session_limit_reached';
}
