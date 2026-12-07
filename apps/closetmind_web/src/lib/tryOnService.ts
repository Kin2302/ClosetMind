import { cleanCloudinaryImageUrl, cleanLocalAssetPath } from '../data/fittingRoomModels';
import type { GarmentItem } from '../data/sampleGarments';
import {
  mapBasicTryOnCategory,
  mapOutfitTryOnCategory,
  type TryOnModelPreset,
} from '../data/tryOnModels';
import { resolveGarmentImageUrl } from '../data/wardrobeRepo';
import { apiPostFormBlob, ApiClientError } from './apiClient';

export const MAX_TRY_ON_IMAGE_BYTES = 8 * 1024 * 1024;

export interface TryOnResultPayload {
  blob: Blob;
  contentType: string;
  cacheHeader: string | null;
}

function extensionFromMime(mime: string, fallbackUrl: string): string {
  const lower = mime.toLowerCase();
  if (lower.includes('png')) return '.png';
  if (lower.includes('webp')) return '.webp';
  if (lower.includes('jpeg') || lower.includes('jpg')) return '.jpg';
  if (/\.png(\?|$)/i.test(fallbackUrl)) return '.png';
  if (/\.webp(\?|$)/i.test(fallbackUrl)) return '.webp';
  return '.jpg';
}

function isAllowedFetchImageUrl(url: string): boolean {
  const trimmed = url.trim();
  if (trimmed.startsWith('/')) {
    return cleanLocalAssetPath(trimmed) !== null;
  }
  return cleanCloudinaryImageUrl(trimmed) !== null;
}

export async function fetchImageAsBlob(
  url: string,
  label: string,
  signal?: AbortSignal,
): Promise<{ blob: Blob; filename: string }> {
  if (!isAllowedFetchImageUrl(url)) {
    throw new ApiClientError(`Đường dẫn ảnh ${label} không hợp lệ hoặc chưa được phép.`);
  }

  let response: Response;
  try {
    response = await fetch(url, { signal });
  } catch (err) {
    if (err instanceof DOMException && err.name === 'AbortError') {
      throw err;
    }
    throw new ApiClientError(`Không thể tải ảnh ${label}. Vui lòng kiểm tra kết nối mạng.`);
  }

  if (!response.ok) {
    throw new ApiClientError(`Không thể tải ảnh ${label}. Vui lòng thử lại.`);
  }

  const blob = await response.blob();
  if (blob.size <= 0) {
    throw new ApiClientError(`Ảnh ${label} đang trống hoặc chưa hợp lệ.`);
  }
  if (blob.size > MAX_TRY_ON_IMAGE_BYTES) {
    throw new ApiClientError(`Ảnh ${label} vượt giới hạn 8 MB. Vui lòng chọn ảnh nhẹ hơn.`);
  }
  if (blob.type && !/^image\/(jpeg|jpg|png|webp)$/i.test(blob.type)) {
    throw new ApiClientError(`Ảnh ${label} cần là định dạng JPEG, PNG hoặc WebP.`);
  }

  const ext = extensionFromMime(blob.type, url);
  return {
    blob,
    filename: `image${ext}`,
  };
}

export async function loadPresetPersonBlob(
  preset: TryOnModelPreset,
  signal?: AbortSignal,
): Promise<{ blob: Blob; filename: string }> {
  return fetchImageAsBlob(preset.assetPath, preset.label.toLowerCase(), signal);
}

export async function runTryOnRequest(params: {
  personBlob: Blob;
  personFilename: string;
  garments: readonly GarmentItem[];
  signal?: AbortSignal;
  onStage?: (stage: 'preparing' | 'processing') => void;
}): Promise<TryOnResultPayload> {
  const { personBlob, personFilename, garments, signal, onStage } = params;
  if (garments.length === 0) {
    throw new ApiClientError('Hãy chọn ít nhất 1 món đồ để mặc thử.');
  }

  onStage?.('preparing');

  const garmentPayloads = await Promise.all(
    garments.map(async (item) => {
      const url = resolveGarmentImageUrl(item);
      if (!url) {
        throw new ApiClientError(`Món "${item.name}" chưa có ảnh để thử đồ.`);
      }
      const loaded = await fetchImageAsBlob(url, item.name, signal);
      return { item, loaded };
    }),
  );

  if (signal?.aborted) {
    throw new DOMException('Aborted', 'AbortError');
  }

  onStage?.('processing');

  const single = garmentPayloads.length === 1 ? garmentPayloads[0] : null;
  const basicCategory = single ? mapBasicTryOnCategory(single.item.category) : null;

  if (single && basicCategory) {
    const formData = new FormData();
    formData.append('PersonImage', personBlob, personFilename);
    formData.append('GarmentImage', single.loaded.blob, single.loaded.filename);
    formData.append('Category', basicCategory);
    formData.append('GarmentPhotoType', 'flat-lay');
    formData.append('ConsentConfirmed', 'true');

    return apiPostFormBlob('/api/try-on', formData, { signal, timeoutMs: 180_000 });
  }

  const formData = new FormData();
  formData.append('PersonImage', personBlob, personFilename);
  formData.append('ConsentConfirmed', 'true');

  garmentPayloads.forEach(({ item, loaded }, index) => {
    const mapped = mapOutfitTryOnCategory(item.category);
    if (!mapped) {
      throw new ApiClientError(`Món "${item.name}" hiện chưa hỗ trợ thử đồ AI.`);
    }
    formData.append('GarmentImages', loaded.blob, loaded.filename);
    formData.append(`Categories[${index}]`, mapped);
    formData.append(`GarmentPhotoTypes[${index}]`, 'flat-lay');
  });

  return apiPostFormBlob('/api/try-on/outfit', formData, {
    signal,
    timeoutMs: 240_000,
  });
}

function waitAbortable(ms: number, signal?: AbortSignal): Promise<void> {
  if (signal?.aborted) {
    return Promise.reject(new DOMException('Aborted', 'AbortError'));
  }
  return new Promise((resolve, reject) => {
    const timer = globalThis.setTimeout(() => {
      signal?.removeEventListener('abort', onAbort);
      resolve();
    }, ms);
    const onAbort = () => {
      globalThis.clearTimeout(timer);
      reject(new DOMException('Aborted', 'AbortError'));
    };
    signal?.addEventListener('abort', onAbort, { once: true });
  });
}

export async function runPreviewTryOnMock(params: {
  signal?: AbortSignal;
  onStage?: (stage: 'preparing' | 'processing') => void;
}): Promise<TryOnResultPayload> {
  const { signal, onStage } = params;
  onStage?.('preparing');
  await waitAbortable(180, signal);

  onStage?.('processing');
  const [loaded] = await Promise.all([
    fetchImageAsBlob('/assets/studio/after.png', 'kết quả mẫu', signal),
    waitAbortable(1350, signal),
  ]);

  return {
    blob: loaded.blob,
    contentType: loaded.blob.type || 'image/png',
    cacheHeader: 'PREVIEW',
  };
}
