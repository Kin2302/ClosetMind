import { sanitizeEnLabel, sanitizeLifeTags } from '../data/fashionAiModels';
import {
  COLOR_LABELS,
  EDITABLE_CATEGORIES,
  FIT_LABELS,
  FORMALITY_LABELS,
  PATTERN_LABELS,
  WEATHER_WEIGHT_LABELS,
} from '../data/wardrobeCatalog';
import { ApiClientError, apiPostForm, apiRequestJson } from './apiClient';
import type { PreparedImage } from './imagePrepare';

export type GarmentRecognitionStatus = 'single' | 'multiple' | 'none' | 'unclear';

export interface GarmentRecognitionResult {
  imageStatus: GarmentRecognitionStatus;
  name: string;
  category: string;
  subcategory: string | null;
  colors: string[];
  pattern: string | null;
  fit: string | null;
  details: string[];
  styleTags: string[];
  formality: string | null;
  weatherWeight: string | null;
  enLabel: string;
  lifeTags: string[];
}

export interface UploadSignatureResponse {
  cloudName: string;
  apiKey: string;
  timestamp: number;
  signature: string;
  folder: string;
  publicId: string;
  fullPublicId: string;
  allowedFormats: string;
  uploadUrl: string;
  maxUploadBytes: number;
  transformation?: string | null;
  uploadPreset?: string | null;
}

export interface UploadedMedia {
  secureUrl: string;
  publicId: string;
}

const VALID_STATUSES = new Set<GarmentRecognitionStatus>([
  'single',
  'multiple',
  'none',
  'unclear',
]);
const VALID_CATEGORIES = new Set<string>(EDITABLE_CATEGORIES);
const VALID_COLORS = new Set<string>(Object.keys(COLOR_LABELS));
const VALID_PATTERNS = new Set<string>(Object.keys(PATTERN_LABELS));
const VALID_FITS = new Set<string>(Object.keys(FIT_LABELS));
const VALID_FORMALITIES = new Set<string>(Object.keys(FORMALITY_LABELS));
const VALID_WEATHER_WEIGHTS = new Set<string>(Object.keys(WEATHER_WEIGHT_LABELS));

function readString(raw: unknown): string {
  return typeof raw === 'string' ? raw.trim() : '';
}

function readOptionalCode(raw: unknown, allowed: Set<string>): string | null {
  const val = readString(raw).toLowerCase();
  return val && allowed.has(val) ? val : null;
}

function readStringList(raw: unknown, maxCount: number, maxLen: number): string[] {
  if (!Array.isArray(raw)) return [];
  const seen = new Set<string>();
  const out: string[] = [];
  for (const item of raw) {
    if (typeof item !== 'string') continue;
    const clean = item.trim().slice(0, maxLen);
    if (!clean) continue;
    const key = clean.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(clean);
    if (out.length >= maxCount) break;
  }
  return out;
}

export function parseRecognitionResult(raw: unknown): GarmentRecognitionResult {
  const data =
    raw && typeof raw === 'object' ? (raw as Record<string, unknown>) : {};
  const rawStatus = readString(data.imageStatus).toLowerCase() as GarmentRecognitionStatus;
  const imageStatus: GarmentRecognitionStatus = VALID_STATUSES.has(rawStatus)
    ? rawStatus
    : 'unclear';

  if (imageStatus !== 'single') {
    return {
      imageStatus,
      name: '',
      category: 'unknown',
      subcategory: null,
      colors: [],
      pattern: null,
      fit: null,
      details: [],
      styleTags: [],
      formality: null,
      weatherWeight: null,
      enLabel: '',
      lifeTags: [],
    };
  }

  const rawCategory = readString(data.category).toLowerCase();
  const category = VALID_CATEGORIES.has(rawCategory) ? rawCategory : 'unknown';

  const rawSubcategory = readString(data.subcategory).slice(0, 60);
  const rawColors = readStringList(data.colors, 5, 32).map((c) => c.toLowerCase());
  const colors = rawColors.filter((c) => VALID_COLORS.has(c));

  return {
    imageStatus: 'single',
    name: readString(data.name).slice(0, 120),
    category,
    subcategory: rawSubcategory || null,
    colors,
    pattern: readOptionalCode(data.pattern, VALID_PATTERNS),
    fit: readOptionalCode(data.fit, VALID_FITS),
    details: readStringList(data.details, 6, 60),
    styleTags: readStringList(data.styleTags, 5, 40),
    formality: readOptionalCode(data.formality, VALID_FORMALITIES),
    weatherWeight: readOptionalCode(data.weatherWeight, VALID_WEATHER_WEIGHTS),
    enLabel: sanitizeEnLabel(data.enLabel) ?? '',
    lifeTags: sanitizeLifeTags(data.lifeTags),
  };
}

export function recognitionStatusNotice(status: GarmentRecognitionStatus): string | null {
  switch (status) {
    case 'single':
      return null;
    case 'multiple':
      return 'Ảnh có nhiều món đồ nên AI chưa tự điền. Bạn có thể chọn ảnh chụp riêng 1 món hoặc tự nhập bên dưới.';
    case 'unclear':
      return 'Ảnh hơi mờ hoặc thiếu sáng nên AI chưa nhận rõ. Bạn có thể đổi ảnh khác hoặc tự điền thông tin.';
    case 'none':
      return 'AI chưa nhận ra món quần áo hay phụ kiện nào trong ảnh này. Bạn vẫn có thể tự nhập thông tin bên dưới.';
  }
}

export async function recognizeGarmentImage(
  image: PreparedImage,
  signal?: AbortSignal,
): Promise<GarmentRecognitionResult> {
  const formData = new FormData();
  formData.append('Image', image.blob, image.filename);
  const raw = await apiPostForm<unknown>('/api/garment-recognition', formData, { signal });
  return parseRecognitionResult(raw);
}

async function uploadMediaBlobToCloudinary(
  blob: Blob,
  filename: string,
  purpose: 'garments' | 'tryon-results',
  signal?: AbortSignal,
): Promise<UploadedMedia> {
  const sig = await apiRequestJson<UploadSignatureResponse>('/api/media/upload-signature', {
    method: 'POST',
    body: { purpose },
    signal,
  });

  if (
    !sig.uploadUrl ||
    !sig.signature ||
    !sig.apiKey ||
    !sig.folder ||
    !sig.publicId ||
    !(sig.timestamp > 0)
  ) {
    throw new ApiClientError('Chữ ký tải ảnh không hợp lệ. Vui lòng thử lại.');
  }

  const maxUploadBytes = sig.maxUploadBytes || 6 * 1024 * 1024;
  if (blob.size > maxUploadBytes) {
    const maxMb = (maxUploadBytes / (1024 * 1024)).toFixed(1);
    throw new ApiClientError(
      `Ảnh vượt quá dung lượng cho phép (${maxMb} MB). Vui lòng chọn ảnh nhẹ hơn.`,
    );
  }

  const formData = new FormData();
  formData.append('api_key', sig.apiKey);
  formData.append('timestamp', String(sig.timestamp));
  formData.append('signature', sig.signature);
  formData.append('folder', sig.folder);
  formData.append('public_id', sig.publicId);
  formData.append('allowed_formats', sig.allowedFormats || 'jpg,jpeg,png,webp');
  if (sig.transformation) {
    formData.append('transformation', sig.transformation);
  }
  if (sig.uploadPreset) {
    formData.append('upload_preset', sig.uploadPreset);
  }
  formData.append('file', blob, filename);

  const controller = new AbortController();
  const timeoutId = globalThis.setTimeout(() => controller.abort(), 45_000);
  const onExternalAbort = () => controller.abort();
  signal?.addEventListener('abort', onExternalAbort, { once: true });

  try {
    const response = await fetch(sig.uploadUrl, {
      method: 'POST',
      body: formData,
      signal: controller.signal,
    });

    if (!response.ok) {
      throw new ApiClientError(
        'Không thể tải ảnh lên kho lưu trữ. Vui lòng thử lại.',
        response.status,
      );
    }

    const decoded = (await response.json()) as Record<string, unknown>;
    const secureUrl =
      readString(decoded.secure_url) || readString(decoded.url);
    const publicId = readString(decoded.public_id) || sig.fullPublicId;

    if (!/^https?:\/\//i.test(secureUrl) || !publicId) {
      throw new ApiClientError('Kho ảnh không trả về đường dẫn hợp lệ. Vui lòng thử lại.');
    }

    return { secureUrl, publicId };
  } catch (err) {
    if (err instanceof ApiClientError) throw err;
    if (err instanceof DOMException && err.name === 'AbortError') {
      if (signal?.aborted) throw err;
      throw new ApiClientError('Tải ảnh lên quá chậm. Vui lòng kiểm tra mạng và thử lại.');
    }
    throw new ApiClientError('Quá trình tải ảnh bị gián đoạn. Vui lòng thử lại.');
  } finally {
    globalThis.clearTimeout(timeoutId);
    signal?.removeEventListener('abort', onExternalAbort);
  }
}

export async function uploadGarmentImageToCloudinary(
  image: PreparedImage,
  signal?: AbortSignal,
): Promise<UploadedMedia> {
  return uploadMediaBlobToCloudinary(image.blob, image.filename, 'garments', signal);
}

export async function uploadTryOnResultToCloudinary(
  blob: Blob,
  filename: string,
  signal?: AbortSignal,
): Promise<UploadedMedia> {
  return uploadMediaBlobToCloudinary(blob, filename, 'tryon-results', signal);
}

export async function deleteGarmentMedia(publicId: string): Promise<boolean> {
  const trimmed = publicId.trim();
  if (!trimmed) return false;
  const result = await apiRequestJson<{ deleted?: boolean; status?: string }>('/api/media', {
    method: 'DELETE',
    body: { publicId: trimmed },
  });
  return result.deleted === true || result.status === 'not found';
}
