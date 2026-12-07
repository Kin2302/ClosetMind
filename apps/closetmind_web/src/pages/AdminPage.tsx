import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import {
  AlertCircle,
  ArrowLeft,
  Clock3,
  LogOut,
  RefreshCw,
  ShieldAlert,
  ShieldCheck,
} from 'lucide-react';
import { getGreetingName, useAuth } from '../auth/AuthContext';
import { AdminHourlyChart } from '../components/app/AdminHourlyChart';
import {
  capabilityLabelVi,
  formatLatencyVi,
  formatLocalDateTimeVi,
  formatLocalTimeVi,
  formatPercentVi,
  formatUptimeVi,
  getQuotaTone,
  PROVIDER_GROUP_ORDER,
  providerDisplayName,
  providerGroupLabelVi,
  providerPriorityLabelVi,
  providerStatusMeta,
  STANDARD_CAPABILITY_KEYS,
  type AdminOverviewResponse,
  type AdminProviderStatus,
} from '../data/adminModels';
import { ApiClientError } from '../lib/apiClient';
import { buildPreviewAdminOverview, fetchAdminOverview } from '../lib/adminService';

export interface AdminPagePreviewProps {
  state?: 'normal' | 'empty' | 'forbidden';
  emailOverride?: string;
  displayNameOverride?: string;
}

type AdminLoadState = 'loading' | 'ready' | 'forbidden' | 'unauthorized' | 'error';

function groupProvidersByRole(
  providers: readonly AdminProviderStatus[],
): Array<{ group: string; items: AdminProviderStatus[] }> {
  const buckets = new Map<string, AdminProviderStatus[]>();
  for (const item of providers) {
    const existing = buckets.get(item.group);
    if (existing) existing.push(item);
    else buckets.set(item.group, [item]);
  }

  const ordered: Array<{ group: string; items: AdminProviderStatus[] }> = [];
  for (const group of PROVIDER_GROUP_ORDER) {
    const items = buckets.get(group);
    if (items && items.length > 0) {
      ordered.push({ group, items });
      buckets.delete(group);
    }
  }
  for (const [group, items] of buckets.entries()) {
    if (items.length > 0) ordered.push({ group, items });
  }
  return ordered;
}

function AdminSkeleton() {
  return (
    <div className="space-y-8" aria-busy="true" aria-label="Đang tải bảng điều khiển quản trị">
      <div className="rounded-2xl border border-sand bg-surface p-4 text-sm text-umber">
        Đang tải số liệu từ máy chủ… (có thể mất vài giây nếu máy chủ đang khởi động lại)
      </div>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
        {Array.from({ length: 4 }, (_, idx) => (
          <div
            key={idx}
            className="h-32 animate-pulse rounded-[20px] border border-sand bg-surface p-5"
          >
            <div className="h-3 w-28 rounded bg-stone" />
            <div className="mt-4 h-8 w-20 rounded bg-stone" />
            <div className="mt-3 h-3 w-36 rounded bg-stone/80" />
          </div>
        ))}
      </div>
      <div className="h-72 animate-pulse rounded-[24px] border border-sand bg-surface" />
      <div className="h-64 animate-pulse rounded-[24px] border border-sand bg-surface" />
      <div className="h-56 animate-pulse rounded-[24px] border border-sand bg-surface" />
    </div>
  );
}

export function AdminPage({ preview }: { preview?: AdminPagePreviewProps } = {}) {
  const { user, signOut } = useAuth();
  const navigate = useNavigate();
  const isPreview = import.meta.env.DEV && Boolean(preview);

  const [overview, setOverview] = useState<AdminOverviewResponse | null>(() => {
    if (!import.meta.env.DEV || !preview || preview.state === 'forbidden') return null;
    return buildPreviewAdminOverview(preview.state === 'empty' ? 'empty' : 'normal');
  });
  const [loadState, setLoadState] = useState<AdminLoadState>(() => {
    if (!preview) return 'loading';
    return preview.state === 'forbidden' ? 'forbidden' : 'ready';
  });
  const [errorMessage, setErrorMessage] = useState<string | null>(() =>
    preview?.state === 'forbidden'
      ? 'Tài khoản này chưa nằm trong danh sách quản trị viên của máy chủ.'
      : null,
  );
  const [refreshing, setRefreshing] = useState(false);

  const activeAbortRef = useRef<AbortController | null>(null);
  const overviewRef = useRef<AdminOverviewResponse | null>(overview);
  overviewRef.current = overview;

  const loadOverview = useCallback(
    async (isManualRefresh: boolean) => {
      if (import.meta.env.DEV && preview) {
        if (preview.state === 'forbidden') {
          setLoadState('forbidden');
          setOverview(null);
          return;
        }
        setRefreshing(true);
        window.setTimeout(() => {
          const next = buildPreviewAdminOverview(preview.state === 'empty' ? 'empty' : 'normal');
          setOverview({
            ...next,
            generatedAtUtc: new Date().toISOString(),
          });
          setLoadState('ready');
          setErrorMessage(null);
          setRefreshing(false);
        }, 160);
        return;
      }

      activeAbortRef.current?.abort();
      const controller = new AbortController();
      activeAbortRef.current = controller;

      if (isManualRefresh && overviewRef.current) {
        setRefreshing(true);
      } else {
        setLoadState('loading');
      }
      setErrorMessage(null);

      try {
        const snapshot = await fetchAdminOverview(controller.signal);
        if (controller.signal.aborted) return;
        setOverview(snapshot);
        setLoadState('ready');
      } catch (err) {
        if (controller.signal.aborted) return;
        if (err instanceof DOMException && err.name === 'AbortError') return;

        if (err instanceof ApiClientError && err.statusCode === 403) {
          setOverview(null);
          setLoadState('forbidden');
          setErrorMessage(err.message);
          return;
        }
        if (err instanceof ApiClientError && err.statusCode === 401) {
          setOverview(null);
          setLoadState('unauthorized');
          setErrorMessage(err.message);
          return;
        }

        const fallbackMsg =
          err instanceof Error
            ? err.message
            : 'Không thể tải số liệu vận hành lúc này. Vui lòng thử lại.';
        setErrorMessage(fallbackMsg);
        setLoadState(overviewRef.current ? 'ready' : 'error');
      } finally {
        if (!controller.signal.aborted) {
          setRefreshing(false);
        }
      }
    },
    [preview],
  );

  useEffect(() => {
    if (preview) {
      if (preview.state === 'forbidden') {
        setOverview(null);
        setLoadState('forbidden');
        setErrorMessage('Tài khoản này chưa nằm trong danh sách quản trị viên của máy chủ.');
      } else if (import.meta.env.DEV && preview) {
        setOverview(buildPreviewAdminOverview(preview.state === 'empty' ? 'empty' : 'normal'));
        setLoadState('ready');
        setErrorMessage(null);
      }
      return;
    }

    void loadOverview(false);
    return () => {
      activeAbortRef.current?.abort();
    };
  }, [preview, loadOverview]);

  const handleSignOut = async () => {
    if (isPreview) {
      navigate('/login', { state: { from: '/admin' }, replace: true });
      return;
    }
    await signOut();
    navigate('/', { replace: true });
  };

  const handleSwitchAccount = async () => {
    if (!isPreview) {
      await signOut();
    }
    navigate('/login', { state: { from: '/admin' }, replace: true });
  };

  const displayName = preview?.displayNameOverride ?? getGreetingName(user);
  const displayEmail = preview?.emailOverride ?? user?.email ?? '';

  const providerGroups = useMemo(
    () => (overview ? groupProvidersByRole(overview.providers) : []),
    [overview],
  );

  const tryOnCap = overview?.capabilities.tryOn;
  const tryOnCacheTotal = (tryOnCap?.cacheHitCount ?? 0) + (tryOnCap?.cacheMissCount ?? 0);
  const totalRejectedToday = overview
    ? overview.dailyQuota.quotaRejectedToday + overview.rateLimits.rateLimitRejectedToday
    : 0;

  const tryOnQuotaRatio =
    overview && overview.dailyQuota.tryOnDailyGlobalLimit > 0
      ? Math.min(
          100,
          Math.round(
            (overview.dailyQuota.tryOnGlobalUsed / overview.dailyQuota.tryOnDailyGlobalLimit) * 100,
          ),
        )
      : 0;

  const tryOnTone = overview
    ? getQuotaTone(
        overview.dailyQuota.tryOnGlobalUsed,
        overview.dailyQuota.tryOnDailyGlobalLimit,
      )
    : 'normal';

  const tryOnBarColor =
    tryOnTone === 'critical'
      ? 'bg-danger'
      : tryOnTone === 'warning'
        ? 'bg-terra'
        : 'bg-sage';

  return (
    <div className="min-h-screen bg-alabaster text-ink">
      {/* Dedicated Admin Top Bar */}
      <header className="sticky top-0 z-40 border-b border-sand bg-alabaster/90 backdrop-blur-md">
        <div className="mx-auto flex h-16 max-w-[1320px] items-center justify-between gap-3 px-4 sm:px-8 lg:px-10">
          <div className="flex min-w-0 items-center gap-3 sm:gap-4">
            <Link to="/" className="font-serif text-xl font-medium text-ink no-underline sm:text-2xl">
              ClosetMind
            </Link>
            <span className="hidden rounded-full border border-terra/30 bg-terra-wash px-3 py-1 text-xs font-medium text-terra-ink sm:inline-flex">
              Quản trị vận hành
            </span>
            <Link
              to="/app/closet"
              className="btn-ghost !min-h-[44px] !px-3 text-xs sm:text-sm"
            >
              <ArrowLeft className="h-4 w-4 shrink-0" aria-hidden="true" />
              <span>Về tủ đồ</span>
            </Link>
          </div>

          <div className="flex items-center gap-2.5 sm:gap-3">
            {(user || displayName) && (
              <div className="flex items-center gap-2">
                {user?.photoUrl ? (
                  <img
                    src={user.photoUrl}
                    alt={user.displayName ?? 'Ảnh đại diện'}
                    className="h-9 w-9 rounded-full border border-sand object-cover"
                  />
                ) : (
                  <span className="flex h-9 w-9 items-center justify-center rounded-full border border-sand bg-terra-wash text-xs font-semibold text-terra-ink">
                    {(displayName[0] ?? 'Q').toUpperCase()}
                  </span>
                )}
                <span className="hidden text-sm font-medium text-ink sm:inline">{displayName}</span>
              </div>
            )}

            <button
              type="button"
              onClick={handleSignOut}
              aria-label="Đăng xuất"
              className="flex min-h-[44px] min-w-[44px] cursor-pointer items-center justify-center rounded-full border border-sand bg-surface text-umber transition-colors hover:bg-stone hover:text-ink md:hidden"
            >
              <LogOut className="h-4 w-4" aria-hidden="true" />
            </button>

            <button
              type="button"
              onClick={handleSignOut}
              className="btn-secondary hidden !min-h-[44px] !px-4 text-xs md:inline-flex"
            >
              <LogOut className="h-3.5 w-3.5" aria-hidden="true" />
              Đăng xuất
            </button>
          </div>
        </div>
      </header>

      <main className="mx-auto max-w-[1320px] px-4 py-8 sm:px-8 sm:py-10 lg:px-10">
        {loadState === 'forbidden' ? (
          <section
            aria-labelledby="admin-forbidden-heading"
            className="mx-auto mt-8 max-w-lg rounded-[28px] border border-sand bg-surface p-7 text-center shadow-xs sm:p-10"
          >
            <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-full border border-terra/30 bg-terra-wash text-terra-ink">
              <ShieldAlert className="h-6 w-6" aria-hidden="true" />
            </div>
            <h1 id="admin-forbidden-heading" className="m-0 mt-5 font-serif text-3xl text-ink">
              Khu vực dành riêng cho quản trị viên
            </h1>
            <p className="m-0 mt-3 text-sm leading-relaxed text-umber">
              {errorMessage ??
                'Tài khoản này chưa nằm trong danh sách quản trị viên được phép xem số liệu hệ thống.'}
            </p>
            {displayEmail && (
              <p className="m-0 mt-3 rounded-xl border border-sand bg-alabaster px-3.5 py-2 text-xs text-umber">
                Đang đăng nhập: <span className="font-semibold text-ink">{displayEmail}</span>
              </p>
            )}
            <div className="mt-7 flex flex-col gap-3 sm:flex-row sm:justify-center">
              <Link to="/app/closet" className="btn-primary">
                <ArrowLeft className="h-4 w-4" aria-hidden="true" />
                Về tủ đồ
              </Link>
              <button type="button" onClick={handleSwitchAccount} className="btn-secondary">
                Đổi tài khoản
              </button>
            </div>
          </section>
        ) : loadState === 'unauthorized' ? (
          <section
            aria-labelledby="admin-unauth-heading"
            className="mx-auto mt-8 max-w-lg rounded-[28px] border border-sand bg-surface p-7 text-center shadow-xs sm:p-10"
          >
            <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-full border border-danger/30 bg-danger-bg text-danger">
              <AlertCircle className="h-6 w-6" aria-hidden="true" />
            </div>
            <h1 id="admin-unauth-heading" className="m-0 mt-5 font-serif text-3xl text-ink">
              Phiên đăng nhập đã hết hạn
            </h1>
            <p className="m-0 mt-3 text-sm leading-relaxed text-umber">
              {errorMessage ?? 'Vui lòng đăng nhập lại để tiếp tục xem số liệu vận hành.'}
            </p>
            <div className="mt-7 flex flex-col gap-3 sm:flex-row sm:justify-center">
              <Link to="/login" state={{ from: '/admin' }} className="btn-primary">
                Đăng nhập lại
              </Link>
              <Link to="/app/closet" className="btn-secondary">
                Về tủ đồ
              </Link>
            </div>
          </section>
        ) : loadState === 'loading' && !overview ? (
          <AdminSkeleton />
        ) : loadState === 'error' && !overview ? (
          <section
            role="alert"
            className="mx-auto mt-8 max-w-lg rounded-[28px] border border-sand bg-surface p-7 text-center shadow-xs sm:p-10"
          >
            <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-full border border-danger/30 bg-danger-bg text-danger">
              <AlertCircle className="h-6 w-6" aria-hidden="true" />
            </div>
            <h1 className="m-0 mt-5 font-serif text-3xl text-ink">
              Chưa kết nối được máy chủ
            </h1>
            <p className="m-0 mt-3 text-sm leading-relaxed text-umber">
              {errorMessage ?? 'Máy chủ đang khởi động hoặc tạm thời gián đoạn.'}
            </p>
            <div className="mt-7 flex flex-col gap-3 sm:flex-row sm:justify-center">
              <button
                type="button"
                onClick={() => void loadOverview(false)}
                className="btn-primary"
              >
                <RefreshCw className="h-4 w-4" aria-hidden="true" />
                Thử lại
              </button>
              <Link to="/app/closet" className="btn-secondary">
                Về tủ đồ
              </Link>
            </div>
          </section>
        ) : overview ? (
          <div className="space-y-8 sm:space-y-10">
            {/* Page Header & Single Primary CTA */}
            <div className="flex flex-col gap-5 border-b border-sand pb-6 lg:flex-row lg:items-end lg:justify-between">
              <div className="max-w-3xl">
                <p className="m-0 text-xs font-semibold uppercase tracking-[0.12em] text-terra-ink">
                  Giám sát vận hành · Bản chạy hiện tại
                </p>
                <h1 className="m-0 mt-2 font-serif text-3xl text-ink sm:text-4xl">
                  Bảng theo dõi hệ thống AI
                </h1>

                <div className="mt-3 flex flex-wrap items-center gap-x-4 gap-y-2 text-xs text-umber sm:text-sm">
                  <span className="inline-flex items-center rounded-full border border-sand bg-surface px-2.5 py-0.5 text-xs font-medium text-ink">
                    {overview.environment}
                  </span>
                  <span className="inline-flex items-center gap-1.5 tabular-nums">
                    <Clock3 className="h-3.5 w-3.5 text-terra-ink" aria-hidden="true" />
                    Chạy liên tục {formatUptimeVi(overview.uptimeSeconds)}
                  </span>
                  <span className="tabular-nums">
                    Từ {formatLocalDateTimeVi(overview.startedAtUtc)}
                  </span>
                  <span className="tabular-nums">
                    Cập nhật {formatLocalTimeVi(overview.generatedAtUtc)}
                  </span>
                </div>

                <p className="m-0 mt-3 inline-flex items-center gap-1.5 text-xs text-umber">
                  <ShieldCheck className="h-4 w-4 shrink-0 text-sage" aria-hidden="true" />
                  Chỉ ghi nhận số liệu vận hành, không đọc ảnh cá nhân người dùng.
                </p>
              </div>

              <div className="shrink-0">
                <button
                  type="button"
                  onClick={() => void loadOverview(true)}
                  disabled={refreshing}
                  aria-busy={refreshing}
                  className="btn-primary w-full sm:w-auto"
                >
                  <RefreshCw
                    className={`h-4 w-4 ${refreshing ? 'animate-spin' : ''}`}
                    aria-hidden="true"
                  />
                  {refreshing ? 'Đang làm mới…' : 'Làm mới số liệu'}
                </button>
              </div>
            </div>

            {errorMessage && (
              <div
                role="alert"
                className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-danger/30 bg-danger-bg px-4 py-3 text-sm text-danger"
              >
                <span>{errorMessage}</span>
                <button
                  type="button"
                  onClick={() => void loadOverview(true)}
                  className="btn-secondary !min-h-[44px] !px-4 text-xs"
                >
                  Thử lại
                </button>
              </div>
            )}

            {/* Block 1: Daily Quota & Volume */}
            <section aria-labelledby="admin-quota-heading">
              <div className="mb-4 flex flex-wrap items-baseline justify-between gap-2">
                <h2 id="admin-quota-heading" className="m-0 font-serif text-2xl text-ink">
                  Hạn mức &amp; Lưu lượng hôm nay
                </h2>
                <span className="text-xs text-umber tabular-nums">
                  Ngày thống kê {overview.dailyQuota.utcDate} (UTC)
                </span>
              </div>

              <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
                {/* Card 1: Try-On Global Quota */}
                <article className="rounded-[20px] border border-sand bg-surface p-5">
                  <p className="m-0 text-xs font-medium uppercase tracking-[0.06em] text-umber">
                    Thử đồ AI hôm nay
                  </p>
                  <p className="m-0 mt-2.5 text-3xl font-semibold text-ink tabular-nums">
                    {overview.dailyQuota.tryOnGlobalUsed}
                    <span className="text-lg font-normal text-umber">
                      {' '}
                      / {overview.dailyQuota.tryOnDailyGlobalLimit}
                    </span>
                  </p>
                  <div
                    aria-hidden="true"
                    className="mt-3 h-2 w-full overflow-hidden rounded-full bg-stone"
                  >
                    <div
                      style={{ width: `${tryOnQuotaRatio}%` }}
                      className={`h-full rounded-full transition-all ${tryOnBarColor}`}
                    />
                  </div>
                  <p className="m-0 mt-2.5 text-xs text-umber tabular-nums">
                    {overview.dailyQuota.tryOnActiveUsers} người dùng · cao nhất{' '}
                    {overview.dailyQuota.tryOnMaxUserUsage}/
                    {overview.dailyQuota.tryOnDailyPerUserLimit} lượt
                  </p>
                </article>

                {/* Card 2: Standard AI Calls */}
                <article className="rounded-[20px] border border-sand bg-surface p-5">
                  <p className="m-0 text-xs font-medium uppercase tracking-[0.06em] text-umber">
                    Lượt gọi AI thường
                  </p>
                  <p className="m-0 mt-2.5 text-3xl font-semibold text-ink tabular-nums">
                    {overview.dailyQuota.standardTotalRequests}
                  </p>
                  <p className="m-0 mt-3 text-xs text-umber tabular-nums">
                    {overview.dailyQuota.standardActiveUsers} người dùng hoạt động
                  </p>
                  <p className="m-0 mt-1 text-xs text-umber tabular-nums">
                    Cao nhất {overview.dailyQuota.standardMaxUserUsage}/
                    {overview.dailyQuota.standardDailyPerUserLimit} lượt mỗi người
                  </p>
                </article>

                {/* Card 3: Try-On Cache Hit Rate */}
                <article className="rounded-[20px] border border-sand bg-surface p-5">
                  <p className="m-0 text-xs font-medium uppercase tracking-[0.06em] text-umber">
                    Tỉ lệ dùng lại Thử đồ
                  </p>
                  <p className="m-0 mt-2.5 text-3xl font-semibold text-ink tabular-nums">
                    {tryOnCacheTotal > 0 ? formatPercentVi(tryOnCap?.cacheHitRate ?? 0) : '—'}
                  </p>
                  <p className="m-0 mt-3 text-xs text-umber tabular-nums">
                    {tryOnCacheTotal > 0
                      ? `${tryOnCap?.cacheHitCount ?? 0} dùng lại · ${tryOnCap?.cacheMissCount ?? 0} chạy GPU mới`
                      : 'Chưa phát sinh lượt thử đồ nào'}
                  </p>
                </article>

                {/* Card 4: Guard Rejections */}
                <article
                  className={`rounded-[20px] border p-5 ${
                    totalRejectedToday > 0
                      ? 'border-terra/35 bg-terra-wash/60'
                      : 'border-sand bg-surface'
                  }`}
                >
                  <p className="m-0 text-xs font-medium uppercase tracking-[0.06em] text-umber">
                    Lượt bị chặn bảo vệ
                  </p>
                  <p
                    className={`m-0 mt-2.5 text-3xl font-semibold tabular-nums ${
                      totalRejectedToday > 0 ? 'text-terra-ink' : 'text-ink'
                    }`}
                  >
                    {totalRejectedToday}
                  </p>
                  <p className="m-0 mt-3 text-xs text-umber tabular-nums">
                    {overview.rateLimits.rateLimitRejectedToday} quá tốc độ phút ·{' '}
                    {overview.dailyQuota.quotaRejectedToday} vượt trần ngày
                  </p>
                </article>
              </div>

              <div className="mt-4 flex flex-wrap items-center gap-x-5 gap-y-1.5 rounded-2xl border border-sand/80 bg-stone/65 px-4 py-3 text-xs text-umber tabular-nums">
                <span className="font-semibold text-ink">Ngưỡng bảo vệ hiện hành:</span>
                <span>
                  AI thường {overview.rateLimits.standardPerMinute}/phút ·{' '}
                  {overview.dailyQuota.standardDailyPerUserLimit}/ngày
                </span>
                <span>
                  Thử đồ AI {overview.rateLimits.tryOnPerMinute}/phút ·{' '}
                  {overview.dailyQuota.tryOnDailyPerUserLimit}/ngày
                </span>
                <span>Quản trị {overview.rateLimits.adminPerMinute}/phút</span>
              </div>
            </section>

            {/* Block 2: 24-Hour Stacked Bar Chart */}
            <AdminHourlyChart
              hourlyUtc={overview.hourlyUtc}
              generatedAtUtc={overview.generatedAtUtc}
              utcDate={overview.dailyQuota.utcDate}
            />

            {/* Block 3: Provider Health & Priority */}
            <section aria-labelledby="admin-providers-heading">
              <div className="mb-4 flex flex-wrap items-baseline justify-between gap-2">
                <h2 id="admin-providers-heading" className="m-0 font-serif text-2xl text-ink">
                  Tình trạng các dịch vụ AI &amp; hạ tầng
                </h2>
                <span className="text-xs text-umber">
                  Thứ tự gọi từ Chính #1 sang Dự phòng khi quá tải
                </span>
              </div>

              <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
                {providerGroups.map(({ group, items }) => (
                  <article
                    key={group}
                    className="rounded-[20px] border border-sand bg-surface p-5"
                  >
                    <h3 className="m-0 font-serif text-lg text-ink">
                      {providerGroupLabelVi(group)}
                    </h3>

                    <ul className="m-0 mt-3.5 list-none divide-y divide-sand/70 p-0">
                      {items.map((provider) => {
                        const meta = providerStatusMeta(provider.status);
                        const totalSamples = provider.successCount + provider.failureCount;

                        return (
                          <li
                            key={`${provider.group}-${provider.name}`}
                            className="flex flex-col gap-2 py-3 first:pt-1 last:pb-0"
                          >
                            <div className="flex flex-wrap items-center justify-between gap-2">
                              <div className="flex flex-wrap items-center gap-2">
                                <span className="text-sm font-semibold text-ink">
                                  {providerDisplayName(provider.name)}
                                </span>
                                <span className="rounded-full border border-sand bg-alabaster px-2 py-0.5 text-[11px] font-medium text-umber">
                                  {providerPriorityLabelVi(provider.priority)}
                                </span>
                              </div>

                              <span
                                className={`inline-flex items-center gap-1.5 rounded-full border px-2.5 py-0.5 text-xs font-medium ${meta.badgeClass}`}
                              >
                                <span
                                  className={`h-2 w-2 rounded-full ${meta.dotClass}`}
                                  aria-hidden="true"
                                />
                                {meta.label}
                              </span>
                            </div>

                            <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1 text-xs text-umber tabular-nums">
                              <span>
                                {provider.successCount} thành công · {provider.failureCount} lỗi
                              </span>
                              <span>
                                TB {formatLatencyVi(provider.avgLatencyMs, totalSamples)} · P95{' '}
                                {formatLatencyVi(provider.p95LatencyMs, totalSamples)}
                              </span>
                            </div>

                            {provider.status === 'degraded' && provider.lastFailureCode !== null && (
                              <p className="m-0 text-xs font-medium text-danger tabular-nums">
                                Lần gọi gần nhất báo lỗi mã {provider.lastFailureCode}
                              </p>
                            )}
                          </li>
                        );
                      })}
                    </ul>
                  </article>
                ))}
              </div>
            </section>

            {/* Block 4: Capability Performance Breakdown */}
            <section aria-labelledby="admin-capabilities-heading">
              <div className="mb-4 flex flex-wrap items-baseline justify-between gap-2">
                <h2 id="admin-capabilities-heading" className="m-0 font-serif text-2xl text-ink">
                  Hiệu năng từng nhóm tính năng
                </h2>
                <span className="text-xs text-umber">
                  P95 là thời gian phản hồi chậm nhất của 95% lượt nhanh nhất
                </span>
              </div>

              {/* Desktop Table */}
              <div className="hidden overflow-hidden rounded-[22px] border border-sand bg-surface md:block">
                <table className="w-full border-collapse text-left text-sm">
                  <thead>
                    <tr className="border-b border-sand bg-alabaster/70 text-xs font-medium uppercase tracking-[0.06em] text-umber">
                      <th scope="col" className="px-5 py-3.5">
                        Nhóm tính năng
                      </th>
                      <th scope="col" className="px-4 py-3.5 text-right">
                        Tổng lượt
                      </th>
                      <th scope="col" className="px-4 py-3.5 text-right">
                        Thành công
                      </th>
                      <th scope="col" className="px-4 py-3.5 text-right">
                        Tốc độ TB
                      </th>
                      <th scope="col" className="px-4 py-3.5 text-right">
                        Mức P95
                      </th>
                      <th scope="col" className="px-4 py-3.5 text-right">
                        Chuyển dự phòng
                      </th>
                      <th scope="col" className="px-5 py-3.5 text-right">
                        Dùng lại đệm
                      </th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-sand/70">
                    {STANDARD_CAPABILITY_KEYS.map((key) => {
                      const cap = overview.capabilities[key];
                      const successRatio =
                        cap.totalRequests > 0 ? cap.successCount / cap.totalRequests : 0;
                      const cacheTotal = cap.cacheHitCount + cap.cacheMissCount;

                      return (
                        <tr key={key} className="transition-colors hover:bg-alabaster/60">
                          <th scope="row" className="px-5 py-4 font-medium text-ink">
                            {capabilityLabelVi(key)}
                          </th>
                          <td className="px-4 py-4 text-right font-semibold text-ink tabular-nums">
                            {cap.totalRequests}
                          </td>
                          <td className="px-4 py-4 text-right text-ink tabular-nums">
                            {cap.totalRequests > 0 ? (
                              <>
                                {formatPercentVi(successRatio)}
                                <span className="ml-1.5 text-xs text-umber">
                                  ({cap.successCount}/{cap.totalRequests})
                                </span>
                              </>
                            ) : (
                              '—'
                            )}
                          </td>
                          <td className="px-4 py-4 text-right text-ink tabular-nums">
                            {formatLatencyVi(cap.avgLatencyMs, cap.totalRequests)}
                          </td>
                          <td className="px-4 py-4 text-right text-ink tabular-nums">
                            {formatLatencyVi(cap.p95LatencyMs, cap.totalRequests)}
                          </td>
                          <td className="px-4 py-4 text-right text-ink tabular-nums">
                            {cap.fallbackCount}
                          </td>
                          <td className="px-5 py-4 text-right text-ink tabular-nums">
                            {cacheTotal > 0 ? formatPercentVi(cap.cacheHitRate) : '—'}
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>

              {/* Mobile Stacked Cards */}
              <div className="space-y-3 md:hidden">
                {STANDARD_CAPABILITY_KEYS.map((key) => {
                  const cap = overview.capabilities[key];
                  const successRatio =
                    cap.totalRequests > 0 ? cap.successCount / cap.totalRequests : 0;
                  const cacheTotal = cap.cacheHitCount + cap.cacheMissCount;

                  return (
                    <article
                      key={key}
                      className="rounded-[20px] border border-sand bg-surface p-4"
                    >
                      <div className="flex items-center justify-between gap-2 border-b border-sand/70 pb-2.5">
                        <h3 className="m-0 font-serif text-lg text-ink">
                          {capabilityLabelVi(key)}
                        </h3>
                        <span className="rounded-full border border-sand bg-alabaster px-2.5 py-0.5 text-xs font-semibold text-ink tabular-nums">
                          {cap.totalRequests} lượt
                        </span>
                      </div>

                      <dl className="m-0 mt-3 grid grid-cols-2 gap-x-4 gap-y-2.5 text-xs">
                        <div>
                          <dt className="text-umber">Thành công</dt>
                          <dd className="m-0 mt-0.5 text-sm font-semibold text-ink tabular-nums">
                            {cap.totalRequests > 0 ? formatPercentVi(successRatio) : '—'}
                          </dd>
                        </div>
                        <div>
                          <dt className="text-umber">Chuyển dự phòng</dt>
                          <dd className="m-0 mt-0.5 text-sm font-semibold text-ink tabular-nums">
                            {cap.fallbackCount}
                          </dd>
                        </div>
                        <div>
                          <dt className="text-umber">Tốc độ TB / P95</dt>
                          <dd className="m-0 mt-0.5 text-sm font-semibold text-ink tabular-nums">
                            {formatLatencyVi(cap.avgLatencyMs, cap.totalRequests)} /{' '}
                            {formatLatencyVi(cap.p95LatencyMs, cap.totalRequests)}
                          </dd>
                        </div>
                        <div>
                          <dt className="text-umber">Dùng lại bộ nhớ đệm</dt>
                          <dd className="m-0 mt-0.5 text-sm font-semibold text-ink tabular-nums">
                            {cacheTotal > 0 ? formatPercentVi(cap.cacheHitRate) : '—'}
                          </dd>
                        </div>
                      </dl>
                    </article>
                  );
                })}
              </div>
            </section>
          </div>
        ) : null}
      </main>
    </div>
  );
}
