import { getApiBaseUrl } from './apiHealth';
import { firebaseAuth } from './firebase';

const DEFAULT_TIMEOUT_MS = 60_000;

export class ApiClientError extends Error {
  readonly statusCode?: number;

  constructor(message: string, statusCode?: number) {
    super(message);
    this.name = 'ApiClientError';
    this.statusCode = statusCode;
  }
}

export async function getFirebaseIdToken(): Promise<string> {
  const currentUser = firebaseAuth?.currentUser;
  if (!currentUser) {
    throw new ApiClientError('Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.', 401);
  }
  return currentUser.getIdToken();
}

const GENERIC_HTTP_TITLES = new Set([
  'bad request',
  'unauthorized',
  'forbidden',
  'not found',
  'too many requests',
  'internal server error',
  'bad gateway',
  'service unavailable',
  'gateway timeout',
]);

export function extractSafeServerMessage(rawText: string): string | null {
  const trimmed = rawText.trim();
  if (!trimmed) return null;
  try {
    const parsed = JSON.parse(trimmed) as Record<string, unknown>;
    const candidates = [parsed.detail, parsed.message, parsed.title];
    for (const rawCandidate of candidates) {
      if (typeof rawCandidate !== 'string') continue;
      const clean = rawCandidate.trim();
      if (
        clean.length > 0 &&
        clean.length <= 200 &&
        !clean.includes('\n') &&
        !clean.includes('<') &&
        !GENERIC_HTTP_TITLES.has(clean.toLowerCase())
      ) {
        return clean;
      }
    }
  } catch {
    // Ignore non-JSON payloads (e.g. HTML gateway pages)
  }
  return null;
}

export function mapHttpError(status: number, bodyText: string): ApiClientError {
  if (status === 401) {
    return new ApiClientError('Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.', 401);
  }
  const serverMsg = extractSafeServerMessage(bodyText);
  if (status === 403) {
    return new ApiClientError(
      serverMsg ?? 'Bạn không có quyền thực hiện thao tác này.',
      403,
    );
  }
  if (status === 413) {
    return new ApiClientError(
      serverMsg ?? 'Ảnh có dung lượng quá lớn. Vui lòng chọn ảnh nhẹ hơn.',
      413,
    );
  }
  if (status === 429) {
    return new ApiClientError(
      serverMsg ?? 'Bạn vừa thao tác hơi nhanh. Vui lòng đợi một lát rồi thử lại.',
      429,
    );
  }
  if (status === 400) {
    return new ApiClientError(
      serverMsg ?? 'Dữ liệu gửi lên chưa hợp lệ. Vui lòng kiểm tra lại.',
      400,
    );
  }
  if (status >= 500) {
    return new ApiClientError(
      serverMsg ??
        'Máy chủ AI đang bận hoặc đang khởi động. Bạn vẫn có thể nhập thông tin thủ công.',
      status,
    );
  }
  return new ApiClientError(
    serverMsg ?? 'Không thể hoàn tất yêu cầu lúc này. Vui lòng thử lại.',
    status,
  );
}

async function performAuthenticatedFetch<T>(
  path: string,
  buildInit: (token: string) => RequestInit,
  opts?: { signal?: AbortSignal; timeoutMs?: number },
): Promise<T> {
  const token = await getFirebaseIdToken();
  const controller = new AbortController();
  let timedOut = false;

  const timeoutId = globalThis.setTimeout(() => {
    timedOut = true;
    controller.abort();
  }, opts?.timeoutMs ?? DEFAULT_TIMEOUT_MS);

  const onExternalAbort = () => controller.abort();
  if (opts?.signal) {
    if (opts.signal.aborted) {
      globalThis.clearTimeout(timeoutId);
      throw new DOMException('Aborted', 'AbortError');
    }
    opts.signal.addEventListener('abort', onExternalAbort, { once: true });
  }

  const normalizedPath = path.startsWith('/') ? path : `/${path}`;
  const url = `${getApiBaseUrl()}${normalizedPath}`;

  try {
    const response = await fetch(url, {
      ...buildInit(token),
      signal: controller.signal,
    });

    if (!response.ok) {
      const errorText = await response.text().catch(() => '');
      throw mapHttpError(response.status, errorText);
    }

    const text = await response.text();
    if (!text) {
      return {} as T;
    }
    return JSON.parse(text) as T;
  } catch (err) {
    if (err instanceof ApiClientError) {
      throw err;
    }
    if (err instanceof DOMException && err.name === 'AbortError') {
      if (timedOut) {
        throw new ApiClientError('Máy chủ phản hồi quá lâu. Vui lòng thử lại sau ít giây.');
      }
      throw err;
    }
    if (err instanceof SyntaxError) {
      throw new ApiClientError('Phản hồi từ máy chủ không đúng định dạng. Vui lòng thử lại.');
    }
    throw new ApiClientError('Không thể kết nối tới máy chủ. Vui lòng kiểm tra mạng.');
  } finally {
    globalThis.clearTimeout(timeoutId);
    opts?.signal?.removeEventListener('abort', onExternalAbort);
  }
}

export function apiRequestJson<T>(
  path: string,
  init: {
    method: 'GET' | 'POST' | 'DELETE';
    body?: unknown;
    signal?: AbortSignal;
    timeoutMs?: number;
  },
): Promise<T> {
  return performAuthenticatedFetch<T>(
    path,
    (token) => {
      const headers: Record<string, string> = {
        Authorization: `Bearer ${token}`,
        Accept: 'application/json',
      };
      const requestInit: RequestInit = {
        method: init.method,
        headers,
      };
      if (init.body !== undefined) {
        headers['Content-Type'] = 'application/json';
        requestInit.body = JSON.stringify(init.body);
      }
      return requestInit;
    },
    { signal: init.signal, timeoutMs: init.timeoutMs },
  );
}

export function apiPostForm<T>(
  path: string,
  formData: FormData,
  opts?: { signal?: AbortSignal; timeoutMs?: number },
): Promise<T> {
  return performAuthenticatedFetch<T>(
    path,
    (token) => ({
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        Accept: 'application/json',
      },
      body: formData,
    }),
    opts,
  );
}

export interface ApiBlobResponse {
  blob: Blob;
  contentType: string;
  cacheHeader: string | null;
}

export async function apiPostFormBlob(
  path: string,
  formData: FormData,
  opts?: { signal?: AbortSignal; timeoutMs?: number },
): Promise<ApiBlobResponse> {
  const token = await getFirebaseIdToken();
  const controller = new AbortController();
  let timedOut = false;

  const timeoutId = globalThis.setTimeout(() => {
    timedOut = true;
    controller.abort();
  }, opts?.timeoutMs ?? 180_000);

  const onExternalAbort = () => controller.abort();
  if (opts?.signal) {
    if (opts.signal.aborted) {
      globalThis.clearTimeout(timeoutId);
      throw new DOMException('Aborted', 'AbortError');
    }
    opts.signal.addEventListener('abort', onExternalAbort, { once: true });
  }

  const normalizedPath = path.startsWith('/') ? path : `/${path}`;
  const url = `${getApiBaseUrl()}${normalizedPath}`;

  try {
    const response = await fetch(url, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        Accept: 'image/*, application/json',
      },
      body: formData,
      signal: controller.signal,
    });

    if (!response.ok) {
      const errorText = await response.text().catch(() => '');
      if (response.status >= 500 && extractSafeServerMessage(errorText) === null) {
        throw new ApiClientError(
          'Phòng thử đồ AI đang bận hoặc đang khởi động máy chủ GPU. Vui lòng thử lại sau ít giây.',
          response.status,
        );
      }
      throw mapHttpError(response.status, errorText);
    }

    const blob = await response.blob();
    if (blob.size === 0 || !['image/png', 'image/jpeg', 'image/webp'].includes(blob.type.toLowerCase())) {
      throw new ApiClientError('Máy chủ trả về ảnh chưa hợp lệ. Vui lòng thử lại.');
    }

    return {
      blob,
      contentType: blob.type || 'image/png',
      cacheHeader: response.headers.get('x-tryon-cache'),
    };
  } catch (err) {
    if (err instanceof ApiClientError) {
      throw err;
    }
    if (err instanceof DOMException && err.name === 'AbortError') {
      if (timedOut) {
        throw new ApiClientError(
          'Phòng thử đồ AI xử lý hơi lâu (GPU có thể đang khởi động). Vui lòng thử lại sau ít giây.',
        );
      }
      throw err;
    }
    throw new ApiClientError('Không thể kết nối tới máy chủ. Vui lòng kiểm tra mạng.');
  } finally {
    globalThis.clearTimeout(timeoutId);
    opts?.signal?.removeEventListener('abort', onExternalAbort);
  }
}
