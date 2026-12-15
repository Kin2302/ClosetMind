import { describe, expect, it } from 'vitest';
import {
  formatHourUtcWithLocal,
  formatLatencyVi,
  formatPercentVi,
  formatUptimeVi,
  getBucketTotalRequests,
  getDailyHourlyTotal,
  getQuotaTone,
  isHourlyActivityEmpty,
  parseAdminOverview,
  pickDefaultSelectedHour,
  PROVIDER_GROUP_ORDER,
  providerDisplayName,
  providerGroupLabelVi,
  providerPriorityLabelVi,
  providerStatusMeta,
  STANDARD_CAPABILITY_KEYS,
} from '../adminModels';
import { buildPreviewAdminOverview } from '../../lib/adminService';

describe('ClosetMind Web Admin Telemetry Models', () => {
  it('parses a full GET /api/admin/overview payload and normalizes 24 UTC hourly buckets', () => {
    const parsed = parseAdminOverview({
      scope: 'instance',
      generatedAtUtc: '2026-12-07T12:15:00Z',
      startedAtUtc: '2026-12-07T08:00:00Z',
      uptimeSeconds: 15300,
      environment: 'Production',
      authEnabled: true,
      dailyQuota: {
        utcDate: '2026-12-07',
        standardTotalRequests: 42,
        standardActiveUsers: 5,
        standardMaxUserUsage: 14,
        standardDailyPerUserLimit: 100,
        tryOnGlobalUsed: 9,
        tryOnDailyGlobalLimit: 80,
        tryOnActiveUsers: 3,
        tryOnMaxUserUsage: 4,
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
          totalRequests: 30,
          successCount: 29,
          failureCount: 1,
          fallbackCount: 1,
          cacheHitCount: 0,
          cacheMissCount: 0,
          cacheHitRate: 0,
          avgLatencyMs: 820,
          p95LatencyMs: 1550,
        },
      },
      providers: [
        {
          group: 'llm',
          name: 'groq',
          isConfigured: true,
          priority: 1,
          status: 'healthy',
          successCount: 29,
          failureCount: 1,
          avgLatencyMs: 820,
          p95LatencyMs: 1550,
          lastSuccessAtUtc: '2026-12-07T12:14:00Z',
          lastFailureAtUtc: '2026-12-07T09:00:00Z',
          lastFailureCode: 502,
        },
      ],
      hourlyUtc: [
        {
          hourUtc: 12,
          llmRequests: 10,
          recognitionRequests: 4,
          tryOnRequests: 3,
          tryOnCacheHits: 1,
          weatherRequests: 2,
          fallbacks: 1,
          errors: 0,
          rateLimited: 0,
        },
      ],
    });

    expect(parsed.environment).toBe('Production');
    expect(parsed.dailyQuota.tryOnGlobalUsed).toBe(9);
    expect(parsed.rateLimits.rateLimitRejectedToday).toBe(2);
    for (const key of STANDARD_CAPABILITY_KEYS) {
      expect(parsed.capabilities[key]).toBeDefined();
    }
    expect(parsed.capabilities.llm.totalRequests).toBe(30);
    expect(parsed.capabilities.tryOn.totalRequests).toBe(0);
    expect(parsed.hourlyUtc).toHaveLength(24);
    expect(parsed.hourlyUtc[12].llmRequests).toBe(10);
    expect(getBucketTotalRequests(parsed.hourlyUtc[12])).toBe(19);
    expect(parsed.hourlyUtc[0].llmRequests).toBe(0);
  });

  it('handles malformed or empty payloads without throwing', () => {
    const parsed = parseAdminOverview(null);
    expect(parsed.hourlyUtc).toHaveLength(24);
    expect(isHourlyActivityEmpty(parsed.hourlyUtc)).toBe(true);
    expect(getDailyHourlyTotal(parsed.hourlyUtc)).toBe(0);
  });

  it('formats Vietnamese uptime, latency, percentages, and UTC/local hour pairs cleanly', () => {
    expect(formatUptimeVi(20)).toBe('< 1 phút');
    expect(formatUptimeVi(14 * 60)).toBe('14 phút');
    expect(formatUptimeVi(4 * 3600 + 18 * 60)).toBe('4 giờ 18 phút');
    expect(formatUptimeVi(2 * 86400 + 3 * 3600)).toBe('2 ngày 3 giờ');

    expect(formatLatencyVi(0, 0)).toBe('—');
    expect(formatLatencyVi(840, 10)).toBe('840 ms');
    expect(formatLatencyVi(1840, 10)).toBe('1,8 giây');

    expect(formatPercentVi(0.625)).toBe('62,5%');
    expect(formatPercentVi(1)).toBe('100%');
    expect(formatPercentVi(0)).toBe('0%');

    const pair = formatHourUtcWithLocal(12, 420);
    expect(pair.utcLabel).toBe('12:00–12:59 UTC');
    expect(pair.localLabel).toBe('19:00 giờ máy');

    expect(providerPriorityLabelVi(1)).toBe('Chính #1');
    expect(providerPriorityLabelVi(2)).toBe('Dự phòng #2');
    expect(providerPriorityLabelVi(null)).toBe('Tùy chọn');

    expect(providerStatusMeta('healthy').label).toBe('Hoạt động tốt');
    expect(providerStatusMeta('degraded').label).toBe('Đang gặp lỗi');
  });

  it('evaluates quota tone thresholds accurately', () => {
    expect(getQuotaTone(0, 0)).toBe('normal');
    expect(getQuotaTone(55, 80)).toBe('normal');
    expect(getQuotaTone(56, 80)).toBe('warning');
    expect(getQuotaTone(71, 80)).toBe('warning');
    expect(getQuotaTone(72, 80)).toBe('critical');
  });

  it('picks busiest hour when active and generatedAtUtc hour when empty', () => {
    const normal = buildPreviewAdminOverview('normal');
    expect(isHourlyActivityEmpty(normal.hourlyUtc)).toBe(false);
    expect(getDailyHourlyTotal(normal.hourlyUtc)).toBeGreaterThan(0);
    expect(pickDefaultSelectedHour(normal.hourlyUtc, normal.generatedAtUtc)).toBe(11);

    const empty = buildPreviewAdminOverview('empty');
    expect(isHourlyActivityEmpty(empty.hourlyUtc)).toBe(true);
    expect(getDailyHourlyTotal(empty.hourlyUtc)).toBe(0);
    expect(pickDefaultSelectedHour(empty.hourlyUtc, empty.generatedAtUtc)).toBe(12);
  });

  it('supports search and fashionAi provider group labels', () => {
    expect(PROVIDER_GROUP_ORDER).toContain('search');
    expect(PROVIDER_GROUP_ORDER).toContain('fashionAi');
    expect(providerGroupLabelVi('search')).toBe('Tìm kiếm địa danh');
    expect(providerGroupLabelVi('fashionAi')).toBe('Lõi AI phối đồ');
    expect(providerDisplayName('met-no')).toBe('MET Norway (Dự phòng)');
    expect(providerDisplayName('gemini-grounding')).toBe('Gemini Google Search');
    expect(providerDisplayName('open-meteo-geo')).toBe('Open-Meteo Geocoding');
    expect(providerDisplayName('fashion-core')).toBe('Modal Fashion AI Core');
  });
});
