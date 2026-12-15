import { apiRequestJson } from './apiClient';
import {
  parseAdminOverview,
  type AdminOverviewResponse,
  type HourlyTelemetryBucket,
} from '../data/adminModels';

export const ADMIN_OVERVIEW_TIMEOUT_MS = 65_000;

export async function fetchAdminOverview(signal?: AbortSignal): Promise<AdminOverviewResponse> {
  const raw = await apiRequestJson<unknown>('/api/admin/overview', {
    method: 'GET',
    signal,
    timeoutMs: ADMIN_OVERVIEW_TIMEOUT_MS,
  });
  return parseAdminOverview(raw);
}

export function buildPreviewAdminOverview(
  variant: 'normal' | 'empty' = 'normal',
): AdminOverviewResponse {
  const now = new Date('2026-12-07T12:15:00.000Z');
  const utcDate = now.toISOString().slice(0, 10);

  if (variant === 'empty') {
    const emptyHours: HourlyTelemetryBucket[] = Array.from({ length: 24 }, (_, hourUtc) => ({
      hourUtc,
      llmRequests: 0,
      recognitionRequests: 0,
      tryOnRequests: 0,
      tryOnCacheHits: 0,
      weatherRequests: 0,
      fallbacks: 0,
      errors: 0,
      rateLimited: 0,
    }));

    return parseAdminOverview({
      scope: 'instance',
      generatedAtUtc: now.toISOString(),
      startedAtUtc: new Date(now.getTime() - 185_000).toISOString(),
      uptimeSeconds: 185,
      environment: 'Production',
      authEnabled: true,
      dailyQuota: {
        utcDate,
        standardTotalRequests: 0,
        standardActiveUsers: 0,
        standardMaxUserUsage: 0,
        standardDailyPerUserLimit: 100,
        tryOnGlobalUsed: 0,
        tryOnDailyGlobalLimit: 80,
        tryOnActiveUsers: 0,
        tryOnMaxUserUsage: 0,
        tryOnDailyPerUserLimit: 15,
        quotaRejectedToday: 0,
      },
      rateLimits: {
        standardPerMinute: 12,
        tryOnPerMinute: 2,
        adminPerMinute: 30,
        rateLimitRejectedToday: 0,
      },
      capabilities: {
        llm: { totalRequests: 0, successCount: 0, failureCount: 0, fallbackCount: 0, cacheHitCount: 0, cacheMissCount: 0, cacheHitRate: 0, avgLatencyMs: 0, p95LatencyMs: 0 },
        recognition: { totalRequests: 0, successCount: 0, failureCount: 0, fallbackCount: 0, cacheHitCount: 0, cacheMissCount: 0, cacheHitRate: 0, avgLatencyMs: 0, p95LatencyMs: 0 },
        tryOn: { totalRequests: 0, successCount: 0, failureCount: 0, fallbackCount: 0, cacheHitCount: 0, cacheMissCount: 0, cacheHitRate: 0, avgLatencyMs: 0, p95LatencyMs: 0 },
        weather: { totalRequests: 0, successCount: 0, failureCount: 0, fallbackCount: 0, cacheHitCount: 0, cacheMissCount: 0, cacheHitRate: 0, avgLatencyMs: 0, p95LatencyMs: 0 },
      },
      providers: [
        { group: 'llm', name: 'groq', isConfigured: true, priority: 1, status: 'ready', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
        { group: 'llm', name: 'gemini', isConfigured: true, priority: 2, status: 'ready', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
        { group: 'fashionAi', name: 'fashion-core', isConfigured: true, priority: 1, status: 'ready', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
        { group: 'vision', name: 'gemini', isConfigured: true, priority: 1, status: 'ready', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
        { group: 'vision', name: 'groq', isConfigured: true, priority: 2, status: 'ready', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
        { group: 'tryOn', name: 'modal', isConfigured: true, priority: 1, status: 'ready', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
        { group: 'tryOn', name: 'fal', isConfigured: true, priority: 2, status: 'ready', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
        { group: 'tryOn', name: 'huggingface', isConfigured: true, priority: 3, status: 'ready', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
        { group: 'tryOn', name: 'omnitry', isConfigured: false, priority: null, status: 'unconfigured', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
        { group: 'weather', name: 'open-meteo', isConfigured: true, priority: 1, status: 'ready', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
        { group: 'media', name: 'cloudinary', isConfigured: true, priority: 1, status: 'ready', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
      ],
      hourlyUtc: emptyHours,
    });
  }

  const hourlySamples: Record<number, Partial<HourlyTelemetryBucket>> = {
    2: { llmRequests: 4, recognitionRequests: 2, weatherRequests: 2 },
    4: { llmRequests: 8, recognitionRequests: 5, tryOnRequests: 2, tryOnCacheHits: 1, weatherRequests: 3 },
    7: { llmRequests: 14, recognitionRequests: 9, tryOnRequests: 5, tryOnCacheHits: 2, weatherRequests: 4, fallbacks: 1 },
    9: { llmRequests: 19, recognitionRequests: 11, tryOnRequests: 7, tryOnCacheHits: 3, weatherRequests: 5, errors: 1, rateLimited: 1 },
    10: { llmRequests: 15, recognitionRequests: 8, tryOnRequests: 6, tryOnCacheHits: 2, weatherRequests: 4 },
    11: { llmRequests: 22, recognitionRequests: 12, tryOnRequests: 9, tryOnCacheHits: 4, weatherRequests: 6, fallbacks: 2, errors: 1 },
    12: { llmRequests: 16, recognitionRequests: 10, tryOnRequests: 7, tryOnCacheHits: 2, weatherRequests: 4, rateLimited: 1 },
  };

  const hourlyUtc: HourlyTelemetryBucket[] = Array.from({ length: 24 }, (_, hourUtc) => ({
    hourUtc,
    llmRequests: 0,
    recognitionRequests: 0,
    tryOnRequests: 0,
    tryOnCacheHits: 0,
    weatherRequests: 0,
    fallbacks: 0,
    errors: 0,
    rateLimited: 0,
    ...hourlySamples[hourUtc],
  }));

  return parseAdminOverview({
    scope: 'instance',
    generatedAtUtc: now.toISOString(),
    startedAtUtc: new Date(now.getTime() - 15_480_000).toISOString(),
    uptimeSeconds: 15_480,
    environment: 'Production',
    authEnabled: true,
    dailyQuota: {
      utcDate,
      standardTotalRequests: 148,
      standardActiveUsers: 19,
      standardMaxUserUsage: 24,
      standardDailyPerUserLimit: 100,
      tryOnGlobalUsed: 22,
      tryOnDailyGlobalLimit: 80,
      tryOnActiveUsers: 6,
      tryOnMaxUserUsage: 7,
      tryOnDailyPerUserLimit: 15,
      quotaRejectedToday: 1,
    },
    rateLimits: {
      standardPerMinute: 12,
      tryOnPerMinute: 2,
      adminPerMinute: 30,
      rateLimitRejectedToday: 2,
    },
    capabilities: {
      llm: {
        totalRequests: 98,
        successCount: 97,
        failureCount: 1,
        fallbackCount: 2,
        cacheHitCount: 0,
        cacheMissCount: 0,
        cacheHitRate: 0,
        avgLatencyMs: 840,
        p95LatencyMs: 1620,
      },
      recognition: {
        totalRequests: 57,
        successCount: 57,
        failureCount: 0,
        fallbackCount: 1,
        cacheHitCount: 0,
        cacheMissCount: 0,
        cacheHitRate: 0,
        avgLatencyMs: 1180,
        p95LatencyMs: 2450,
      },
      tryOn: {
        totalRequests: 36,
        successCount: 35,
        failureCount: 1,
        fallbackCount: 1,
        cacheHitCount: 14,
        cacheMissCount: 22,
        cacheHitRate: 0.3889,
        avgLatencyMs: 6850,
        p95LatencyMs: 18400,
      },
      weather: {
        totalRequests: 28,
        successCount: 28,
        failureCount: 0,
        fallbackCount: 0,
        cacheHitCount: 21,
        cacheMissCount: 7,
        cacheHitRate: 0.75,
        avgLatencyMs: 190,
        p95LatencyMs: 420,
      },
    },
    providers: [
      { group: 'llm', name: 'groq', isConfigured: true, priority: 1, status: 'healthy', successCount: 95, failureCount: 1, avgLatencyMs: 790, p95LatencyMs: 1480, lastSuccessAtUtc: '2026-12-07T12:12:00Z', lastFailureAtUtc: '2026-12-07T09:18:00Z', lastFailureCode: 502 },
      { group: 'llm', name: 'gemini', isConfigured: true, priority: 2, status: 'healthy', successCount: 2, failureCount: 0, avgLatencyMs: 1210, p95LatencyMs: 1420, lastSuccessAtUtc: '2026-12-07T09:18:05Z', lastFailureAtUtc: null, lastFailureCode: null },
      { group: 'fashionAi', name: 'fashion-core', isConfigured: true, priority: 1, status: 'healthy', successCount: 97, failureCount: 0, avgLatencyMs: 440, p95LatencyMs: 680, lastSuccessAtUtc: '2026-12-07T12:12:00Z', lastFailureAtUtc: null, lastFailureCode: null },
      { group: 'vision', name: 'gemini', isConfigured: true, priority: 1, status: 'healthy', successCount: 56, failureCount: 0, avgLatencyMs: 1160, p95LatencyMs: 2410, lastSuccessAtUtc: '2026-12-07T12:09:00Z', lastFailureAtUtc: null, lastFailureCode: null },
      { group: 'vision', name: 'groq', isConfigured: true, priority: 2, status: 'healthy', successCount: 1, failureCount: 0, avgLatencyMs: 1340, p95LatencyMs: 1340, lastSuccessAtUtc: '2026-12-07T07:40:00Z', lastFailureAtUtc: null, lastFailureCode: null },
      { group: 'tryOn', name: 'modal', isConfigured: true, priority: 1, status: 'healthy', successCount: 21, failureCount: 1, avgLatencyMs: 11200, p95LatencyMs: 19500, lastSuccessAtUtc: '2026-12-07T12:05:00Z', lastFailureAtUtc: '2026-12-07T11:20:00Z', lastFailureCode: 504 },
      { group: 'tryOn', name: 'fal', isConfigured: true, priority: 2, status: 'ready', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
      { group: 'tryOn', name: 'huggingface', isConfigured: true, priority: 3, status: 'degraded', successCount: 0, failureCount: 1, avgLatencyMs: 3200, p95LatencyMs: 3200, lastSuccessAtUtc: null, lastFailureAtUtc: '2026-12-07T11:20:06Z', lastFailureCode: 503 },
      { group: 'tryOn', name: 'omnitry', isConfigured: false, priority: null, status: 'unconfigured', successCount: 0, failureCount: 0, avgLatencyMs: 0, p95LatencyMs: 0, lastSuccessAtUtc: null, lastFailureAtUtc: null, lastFailureCode: null },
      { group: 'weather', name: 'open-meteo', isConfigured: true, priority: 1, status: 'healthy', successCount: 7, failureCount: 0, avgLatencyMs: 260, p95LatencyMs: 420, lastSuccessAtUtc: '2026-12-07T12:00:00Z', lastFailureAtUtc: null, lastFailureCode: null },
      { group: 'media', name: 'cloudinary', isConfigured: true, priority: 1, status: 'healthy', successCount: 14, failureCount: 0, avgLatencyMs: 310, p95LatencyMs: 580, lastSuccessAtUtc: '2026-12-07T11:55:00Z', lastFailureAtUtc: null, lastFailureCode: null },
    ],
    hourlyUtc,
  });
}
