export type ProviderStatusKind = 'healthy' | 'ready' | 'degraded' | 'unconfigured';

export interface UsageQuotaSnapshot {
  utcDate: string;
  standardTotalRequests: number;
  standardActiveUsers: number;
  standardMaxUserUsage: number;
  standardDailyPerUserLimit: number;
  tryOnGlobalUsed: number;
  tryOnDailyGlobalLimit: number;
  tryOnActiveUsers: number;
  tryOnMaxUserUsage: number;
  tryOnDailyPerUserLimit: number;
  quotaRejectedToday: number;
}

export interface AdminRateLimitSnapshot {
  standardPerMinute: number;
  tryOnPerMinute: number;
  adminPerMinute: number;
  rateLimitRejectedToday: number;
}

export interface CapabilityTelemetrySnapshot {
  totalRequests: number;
  successCount: number;
  failureCount: number;
  fallbackCount: number;
  cacheHitCount: number;
  cacheMissCount: number;
  cacheHitRate: number;
  avgLatencyMs: number;
  p95LatencyMs: number;
}

export interface AdminProviderStatus {
  group: string;
  name: string;
  isConfigured: boolean;
  priority: number | null;
  status: ProviderStatusKind;
  successCount: number;
  failureCount: number;
  avgLatencyMs: number;
  p95LatencyMs: number;
  lastSuccessAtUtc: string | null;
  lastFailureAtUtc: string | null;
  lastFailureCode: number | null;
}

export interface HourlyTelemetryBucket {
  hourUtc: number;
  llmRequests: number;
  recognitionRequests: number;
  tryOnRequests: number;
  tryOnCacheHits: number;
  weatherRequests: number;
  fallbacks: number;
  errors: number;
  rateLimited: number;
}

export interface AdminOverviewResponse {
  scope: string;
  generatedAtUtc: string;
  startedAtUtc: string;
  uptimeSeconds: number;
  environment: string;
  authEnabled: boolean;
  dailyQuota: UsageQuotaSnapshot;
  rateLimits: AdminRateLimitSnapshot;
  capabilities: Record<string, CapabilityTelemetrySnapshot>;
  providers: AdminProviderStatus[];
  hourlyUtc: HourlyTelemetryBucket[];
}

export const STANDARD_CAPABILITY_KEYS = ['llm', 'recognition', 'tryOn', 'weather'] as const;
export const PROVIDER_GROUP_ORDER = [
  'llm',
  'fashionAi',
  'vision',
  'tryOn',
  'weather',
  'search',
  'media',
] as const;

function asRecord(raw: unknown): Record<string, unknown> {
  return raw !== null && typeof raw === 'object' && !Array.isArray(raw)
    ? (raw as Record<string, unknown>)
    : {};
}

function readString(raw: unknown, fallback = ''): string {
  return typeof raw === 'string' ? raw.trim() : fallback;
}

function readNullableString(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  return trimmed.length > 0 ? trimmed : null;
}

function readNumber(raw: unknown, fallback = 0): number {
  return typeof raw === 'number' && Number.isFinite(raw) ? raw : fallback;
}

function readInt(raw: unknown, fallback = 0): number {
  return typeof raw === 'number' && Number.isFinite(raw) ? Math.trunc(raw) : fallback;
}

function readNullableInt(raw: unknown): number | null {
  return typeof raw === 'number' && Number.isFinite(raw) ? Math.trunc(raw) : null;
}

function readBoolean(raw: unknown, fallback = false): boolean {
  return typeof raw === 'boolean' ? raw : fallback;
}

function emptyCapability(): CapabilityTelemetrySnapshot {
  return {
    totalRequests: 0,
    successCount: 0,
    failureCount: 0,
    fallbackCount: 0,
    cacheHitCount: 0,
    cacheMissCount: 0,
    cacheHitRate: 0,
    avgLatencyMs: 0,
    p95LatencyMs: 0,
  };
}

function parseCapability(raw: unknown): CapabilityTelemetrySnapshot {
  const obj = asRecord(raw);
  return {
    totalRequests: Math.max(0, readInt(obj.totalRequests)),
    successCount: Math.max(0, readInt(obj.successCount)),
    failureCount: Math.max(0, readInt(obj.failureCount)),
    fallbackCount: Math.max(0, readInt(obj.fallbackCount)),
    cacheHitCount: Math.max(0, readInt(obj.cacheHitCount)),
    cacheMissCount: Math.max(0, readInt(obj.cacheMissCount)),
    cacheHitRate: Math.min(1, Math.max(0, readNumber(obj.cacheHitRate))),
    avgLatencyMs: Math.max(0, readNumber(obj.avgLatencyMs)),
    p95LatencyMs: Math.max(0, readNumber(obj.p95LatencyMs)),
  };
}

function normalizeProviderStatus(raw: unknown): ProviderStatusKind {
  switch (readString(raw).toLowerCase()) {
    case 'healthy':
      return 'healthy';
    case 'ready':
      return 'ready';
    case 'degraded':
      return 'degraded';
    default:
      return 'unconfigured';
  }
}

function parseProvider(raw: unknown): AdminProviderStatus {
  const obj = asRecord(raw);
  return {
    group: readString(obj.group, 'other'),
    name: readString(obj.name, 'unknown'),
    isConfigured: readBoolean(obj.isConfigured),
    priority: readNullableInt(obj.priority),
    status: normalizeProviderStatus(obj.status),
    successCount: Math.max(0, readInt(obj.successCount)),
    failureCount: Math.max(0, readInt(obj.failureCount)),
    avgLatencyMs: Math.max(0, readNumber(obj.avgLatencyMs)),
    p95LatencyMs: Math.max(0, readNumber(obj.p95LatencyMs)),
    lastSuccessAtUtc: readNullableString(obj.lastSuccessAtUtc),
    lastFailureAtUtc: readNullableString(obj.lastFailureAtUtc),
    lastFailureCode: readNullableInt(obj.lastFailureCode),
  };
}

function emptyHourlyBucket(hourUtc: number): HourlyTelemetryBucket {
  return {
    hourUtc,
    llmRequests: 0,
    recognitionRequests: 0,
    tryOnRequests: 0,
    tryOnCacheHits: 0,
    weatherRequests: 0,
    fallbacks: 0,
    errors: 0,
    rateLimited: 0,
  };
}

export function parseAdminOverview(raw: unknown): AdminOverviewResponse {
  const obj = asRecord(raw);
  const quotaObj = asRecord(obj.dailyQuota);
  const rateObj = asRecord(obj.rateLimits);
  const capsObj = asRecord(obj.capabilities);

  const capabilities: Record<string, CapabilityTelemetrySnapshot> = {};
  for (const key of STANDARD_CAPABILITY_KEYS) {
    capabilities[key] = capsObj[key] ? parseCapability(capsObj[key]) : emptyCapability();
  }
  for (const [key, value] of Object.entries(capsObj)) {
    if (!(key in capabilities)) {
      capabilities[key] = parseCapability(value);
    }
  }

  const providers = Array.isArray(obj.providers) ? obj.providers.map(parseProvider) : [];

  const bucketsByHour = new Map<number, HourlyTelemetryBucket>();
  if (Array.isArray(obj.hourlyUtc)) {
    for (const entry of obj.hourlyUtc) {
      const b = asRecord(entry);
      const hour = readInt(b.hourUtc, -1);
      if (hour >= 0 && hour <= 23) {
        bucketsByHour.set(hour, {
          hourUtc: hour,
          llmRequests: Math.max(0, readInt(b.llmRequests)),
          recognitionRequests: Math.max(0, readInt(b.recognitionRequests)),
          tryOnRequests: Math.max(0, readInt(b.tryOnRequests)),
          tryOnCacheHits: Math.max(0, readInt(b.tryOnCacheHits)),
          weatherRequests: Math.max(0, readInt(b.weatherRequests)),
          fallbacks: Math.max(0, readInt(b.fallbacks)),
          errors: Math.max(0, readInt(b.errors)),
          rateLimited: Math.max(0, readInt(b.rateLimited)),
        });
      }
    }
  }

  const hourlyUtc: HourlyTelemetryBucket[] = [];
  for (let h = 0; h < 24; h++) {
    hourlyUtc.push(bucketsByHour.get(h) ?? emptyHourlyBucket(h));
  }

  const nowIso = new Date().toISOString();

  return {
    scope: readString(obj.scope, 'instance'),
    generatedAtUtc: readString(obj.generatedAtUtc, nowIso),
    startedAtUtc: readString(obj.startedAtUtc, nowIso),
    uptimeSeconds: Math.max(0, readInt(obj.uptimeSeconds)),
    environment: readString(obj.environment, 'Production'),
    authEnabled: readBoolean(obj.authEnabled, true),
    dailyQuota: {
      utcDate: readString(quotaObj.utcDate, nowIso.slice(0, 10)),
      standardTotalRequests: Math.max(0, readInt(quotaObj.standardTotalRequests)),
      standardActiveUsers: Math.max(0, readInt(quotaObj.standardActiveUsers)),
      standardMaxUserUsage: Math.max(0, readInt(quotaObj.standardMaxUserUsage)),
      standardDailyPerUserLimit: Math.max(0, readInt(quotaObj.standardDailyPerUserLimit)),
      tryOnGlobalUsed: Math.max(0, readInt(quotaObj.tryOnGlobalUsed)),
      tryOnDailyGlobalLimit: Math.max(0, readInt(quotaObj.tryOnDailyGlobalLimit)),
      tryOnActiveUsers: Math.max(0, readInt(quotaObj.tryOnActiveUsers)),
      tryOnMaxUserUsage: Math.max(0, readInt(quotaObj.tryOnMaxUserUsage)),
      tryOnDailyPerUserLimit: Math.max(0, readInt(quotaObj.tryOnDailyPerUserLimit)),
      quotaRejectedToday: Math.max(0, readInt(quotaObj.quotaRejectedToday)),
    },
    rateLimits: {
      standardPerMinute: Math.max(0, readInt(rateObj.standardPerMinute)),
      tryOnPerMinute: Math.max(0, readInt(rateObj.tryOnPerMinute)),
      adminPerMinute: Math.max(0, readInt(rateObj.adminPerMinute)),
      rateLimitRejectedToday: Math.max(0, readInt(rateObj.rateLimitRejectedToday)),
    },
    capabilities,
    providers,
    hourlyUtc,
  };
}

export function getBucketTotalRequests(bucket: HourlyTelemetryBucket): number {
  return (
    bucket.llmRequests +
    bucket.recognitionRequests +
    bucket.tryOnRequests +
    bucket.weatherRequests
  );
}

export function getDailyHourlyTotal(hourlyUtc: readonly HourlyTelemetryBucket[]): number {
  let sum = 0;
  for (const bucket of hourlyUtc) {
    sum += getBucketTotalRequests(bucket);
  }
  return sum;
}

export function isHourlyActivityEmpty(hourlyUtc: readonly HourlyTelemetryBucket[]): boolean {
  return hourlyUtc.every(
    (b) => getBucketTotalRequests(b) === 0 && b.errors === 0 && b.rateLimited === 0,
  );
}

export function pickDefaultSelectedHour(
  hourlyUtc: readonly HourlyTelemetryBucket[],
  generatedAtUtc: string,
): number {
  let bestHour = -1;
  let bestScore = 0;

  for (const bucket of hourlyUtc) {
    const score = getBucketTotalRequests(bucket) + bucket.errors + bucket.rateLimited;
    if (score > bestScore) {
      bestScore = score;
      bestHour = bucket.hourUtc;
    }
  }

  if (bestHour >= 0) return bestHour;

  const parsed = new Date(generatedAtUtc);
  return Number.isNaN(parsed.getTime()) ? 0 : parsed.getUTCHours();
}

export function getQuotaTone(used: number, limit: number): 'normal' | 'warning' | 'critical' {
  if (!Number.isFinite(limit) || limit <= 0) return 'normal';
  const ratio = Math.max(0, used) / limit;
  if (ratio >= 0.9) return 'critical';
  if (ratio >= 0.7) return 'warning';
  return 'normal';
}

export function formatUptimeVi(seconds: number): string {
  if (!Number.isFinite(seconds) || seconds < 60) return '< 1 phút';
  const totalMinutes = Math.floor(seconds / 60);
  if (totalMinutes < 60) return `${totalMinutes} phút`;

  const totalHours = Math.floor(totalMinutes / 60);
  const mins = totalMinutes % 60;
  if (totalHours < 24) {
    return mins > 0 ? `${totalHours} giờ ${mins} phút` : `${totalHours} giờ`;
  }

  const days = Math.floor(totalHours / 24);
  const hours = totalHours % 24;
  return hours > 0 ? `${days} ngày ${hours} giờ` : `${days} ngày`;
}

export function formatLatencyVi(ms: number, sampleCount?: number): string {
  if (sampleCount === 0 || !Number.isFinite(ms) || ms <= 0) return '—';
  if (ms < 1000) return `${Math.round(ms)} ms`;
  const seconds = (ms / 1000).toFixed(1).replace('.', ',');
  return `${seconds} giây`;
}

export function formatPercentVi(ratio: number): string {
  if (!Number.isFinite(ratio)) return '0%';
  const pct = Math.min(100, Math.max(0, ratio * 100));
  const rounded = Math.round(pct * 10) / 10;
  return `${String(rounded).replace('.', ',')}%`;
}

export function formatLocalTimeVi(iso: string | null): string {
  if (!iso) return '—';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '—';
  return d.toLocaleTimeString('vi-VN', {
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hour12: false,
  });
}

export function formatLocalDateTimeVi(iso: string | null): string {
  if (!iso) return '—';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '—';
  const day = String(d.getDate()).padStart(2, '0');
  const month = String(d.getMonth() + 1).padStart(2, '0');
  const hh = String(d.getHours()).padStart(2, '0');
  const mm = String(d.getMinutes()).padStart(2, '0');
  return `${day}/${month} ${hh}:${mm}`;
}

export function formatHourUtcWithLocal(
  hourUtc: number,
  tzOffsetMinutes: number = -new Date().getTimezoneOffset(),
): { utcLabel: string; localLabel: string } {
  const clampedHour = ((Math.trunc(hourUtc) % 24) + 24) % 24;
  const hhUtc = String(clampedHour).padStart(2, '0');
  const totalMinutes = (((clampedHour * 60 + tzOffsetMinutes) % 1440) + 1440) % 1440;
  const localH = String(Math.floor(totalMinutes / 60)).padStart(2, '0');
  const localM = String(totalMinutes % 60).padStart(2, '0');
  return {
    utcLabel: `${hhUtc}:00–${hhUtc}:59 UTC`,
    localLabel: `${localH}:${localM} giờ máy`,
  };
}

export function capabilityLabelVi(key: string): string {
  switch (key) {
    case 'llm':
      return 'Phối đồ & Lịch tuần';
    case 'recognition':
      return 'Nhận diện ảnh món đồ';
    case 'tryOn':
      return 'Thử đồ AI';
    case 'weather':
      return 'Thời tiết';
    default:
      return key;
  }
}

export function providerGroupLabelVi(group: string): string {
  switch (group) {
    case 'llm':
      return 'Phối đồ & Lịch tuần';
    case 'fashionAi':
      return 'Lõi AI phối đồ';
    case 'vision':
      return 'Nhận diện ảnh món đồ';
    case 'tryOn':
      return 'Thử đồ AI (GPU)';
    case 'weather':
      return 'Thời tiết';
    case 'search':
      return 'Tìm kiếm địa danh';
    case 'media':
      return 'Lưu trữ ảnh';
    default:
      return group;
  }
}

export function providerDisplayName(name: string): string {
  switch (name.toLowerCase()) {
    case 'groq':
      return 'Groq';
    case 'gemini':
      return 'Google Gemini';
    case 'modal':
      return 'Modal GPU (FASHN 1.5)';
    case 'fal':
      return 'fal.ai';
    case 'huggingface':
      return 'Hugging Face Space';
    case 'omnitry':
      return 'Modal OmniTry';
    case 'open-meteo':
      return 'Open-Meteo';
    case 'met-no':
      return 'MET Norway (Dự phòng)';
    case 'gemini-grounding':
      return 'Gemini Google Search';
    case 'open-meteo-geo':
      return 'Open-Meteo Geocoding';
    case 'cloudinary':
      return 'Cloudinary';
    case 'fashion-core':
      return 'Modal Fashion AI Core';
    default:
      return name;
  }
}

export function providerPriorityLabelVi(priority: number | null): string {
  if (priority === null) return 'Tùy chọn';
  if (priority === 1) return 'Chính #1';
  return `Dự phòng #${priority}`;
}

export function providerStatusMeta(status: ProviderStatusKind): {
  label: string;
  dotClass: string;
  badgeClass: string;
} {
  switch (status) {
    case 'healthy':
      return {
        label: 'Hoạt động tốt',
        dotClass: 'bg-sage',
        badgeClass: 'border-sage/30 bg-sage-mist text-sage',
      };
    case 'ready':
      return {
        label: 'Sẵn sàng',
        dotClass: 'bg-umber',
        badgeClass: 'border-sand bg-stone text-ink',
      };
    case 'degraded':
      return {
        label: 'Đang gặp lỗi',
        dotClass: 'bg-danger',
        badgeClass: 'border-danger/30 bg-danger-bg text-danger',
      };
    case 'unconfigured':
    default:
      return {
        label: 'Chưa bật',
        dotClass: 'bg-sand',
        badgeClass: 'border-sand/80 bg-alabaster text-umber',
      };
  }
}
