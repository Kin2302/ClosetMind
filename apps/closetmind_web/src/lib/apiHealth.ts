export type BackendHealthStatus = 'waking' | 'ready' | 'offline';

export interface BackendHealthResult {
  status: BackendHealthStatus;
  latencyMs?: number;
}

const DEFAULT_API_BASE_URL = 'https://closetmind-jkn9.onrender.com';

export function getApiBaseUrl(): string {
  const configured = import.meta.env.VITE_API_BASE_URL as string | undefined;
  const trimmed = configured?.trim();
  return trimmed ? trimmed.replace(/\/+$/, '') : DEFAULT_API_BASE_URL;
}

export async function checkBackendHealth(
  externalSignal?: AbortSignal,
): Promise<BackendHealthResult> {
  const controller = new AbortController();
  const timeoutId = globalThis.setTimeout(() => controller.abort(), 60_000);

  const onExternalAbort = () => controller.abort();
  externalSignal?.addEventListener('abort', onExternalAbort, { once: true });

  const startedAt = performance.now();
  try {
    const response = await fetch(`${getApiBaseUrl()}/health`, {
      method: 'GET',
      signal: controller.signal,
      headers: { Accept: 'application/json' },
    });
    if (!response.ok) {
      return { status: 'offline' };
    }
    return {
      status: 'ready',
      latencyMs: Math.round(performance.now() - startedAt),
    };
  } catch {
    return { status: 'offline' };
  } finally {
    globalThis.clearTimeout(timeoutId);
    externalSignal?.removeEventListener('abort', onExternalAbort);
  }
}
