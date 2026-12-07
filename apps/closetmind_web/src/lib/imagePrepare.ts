export interface PreparedImage {
  blob: Blob;
  filename: string;
  contentType: string;
  width: number;
  height: number;
}

export const ALLOWED_IMAGE_MIME_TYPES = [
  'image/jpeg',
  'image/png',
  'image/webp',
] as const;

export const MAX_INPUT_BYTES = 20 * 1024 * 1024;
export const MAX_OUTPUT_BYTES = 5 * 1024 * 1024;
export const MAX_DIMENSION = 1600;

const ALLOWED_EXTENSION_RE = /\.(jpe?g|png|webp)$/i;

function isAllowedImageFile(file: File): boolean {
  if (file.type) {
    return (ALLOWED_IMAGE_MIME_TYPES as readonly string[]).includes(file.type.toLowerCase());
  }
  return ALLOWED_EXTENSION_RE.test(file.name);
}

function toJpegFilename(originalName: string): string {
  const stripped = originalName.trim().replace(/\.[^.]+$/, '');
  const safeBase = stripped.replace(/[^a-zA-Z0-9_-]+/g, '-').replace(/^-+|-+$/g, '');
  return `${safeBase || 'garment'}.jpg`;
}

async function decodeImageFallback(file: File): Promise<{
  source: CanvasImageSource;
  width: number;
  height: number;
  cleanup: () => void;
}> {
  const objectUrl = URL.createObjectURL(file);
  try {
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const el = new Image();
      el.onload = () => resolve(el);
      el.onerror = () => reject(new Error('Không thể đọc file ảnh này.'));
      el.src = objectUrl;
    });
    return {
      source: img,
      width: img.naturalWidth,
      height: img.naturalHeight,
      cleanup: () => URL.revokeObjectURL(objectUrl),
    };
  } catch (err) {
    URL.revokeObjectURL(objectUrl);
    throw err;
  }
}

async function decodeImage(file: File): Promise<{
  source: CanvasImageSource;
  width: number;
  height: number;
  cleanup: () => void;
}> {
  if (typeof createImageBitmap === 'function') {
    try {
      const bitmap = await createImageBitmap(file);
      return {
        source: bitmap,
        width: bitmap.width,
        height: bitmap.height,
        cleanup: () => bitmap.close(),
      };
    } catch {
      // Fallback to HTMLImageElement if createImageBitmap fails on this file
    }
  }
  return decodeImageFallback(file);
}

function canvasToJpegBlob(canvas: HTMLCanvasElement, quality: number): Promise<Blob> {
  return new Promise((resolve, reject) => {
    canvas.toBlob(
      (blob) => {
        if (!blob) {
          reject(new Error('Không thể xử lý ảnh để tải lên. Vui lòng thử ảnh khác.'));
          return;
        }
        resolve(blob);
      },
      'image/jpeg',
      quality,
    );
  });
}

export async function prepareGarmentImage(file: File): Promise<PreparedImage> {
  if (!file || file.size <= 0) {
    throw new Error('Ảnh trống hoặc không đọc được. Vui lòng chọn ảnh khác.');
  }
  if (!isAllowedImageFile(file)) {
    throw new Error('Vui lòng chọn ảnh định dạng JPG, PNG hoặc WebP.');
  }
  if (file.size > MAX_INPUT_BYTES) {
    throw new Error('Ảnh vượt quá 20 MB. Vui lòng chọn ảnh nhẹ hơn.');
  }

  const decoded = await decodeImage(file);
  try {
    if (decoded.width <= 0 || decoded.height <= 0) {
      throw new Error('Kích thước ảnh không hợp lệ. Vui lòng chọn ảnh khác.');
    }

    const scale = Math.min(1, MAX_DIMENSION / Math.max(decoded.width, decoded.height));
    const targetWidth = Math.max(1, Math.round(decoded.width * scale));
    const targetHeight = Math.max(1, Math.round(decoded.height * scale));

    const canvas = document.createElement('canvas');
    canvas.width = targetWidth;
    canvas.height = targetHeight;

    const ctx = canvas.getContext('2d');
    if (!ctx) {
      throw new Error('Trình duyệt không hỗ trợ xử lý ảnh.');
    }

    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, targetWidth, targetHeight);
    ctx.drawImage(decoded.source, 0, 0, targetWidth, targetHeight);

    let blob = await canvasToJpegBlob(canvas, 0.86);
    if (blob.size > MAX_OUTPUT_BYTES) {
      blob = await canvasToJpegBlob(canvas, 0.72);
    }
    if (blob.size > MAX_OUTPUT_BYTES) {
      throw new Error('Ảnh sau khi thu gọn vẫn quá lớn. Vui lòng chọn ảnh khác.');
    }

    return {
      blob,
      filename: toJpegFilename(file.name),
      contentType: 'image/jpeg',
      width: targetWidth,
      height: targetHeight,
    };
  } finally {
    decoded.cleanup();
  }
}
