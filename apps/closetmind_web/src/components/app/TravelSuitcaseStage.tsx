import {
  Component,
  Suspense,
  lazy,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from 'react';
import { useReducedMotion } from 'motion/react';
import {
  CalendarDays,
  CheckSquare,
  Compass,
  Loader2,
  Luggage,
  MapPin,
  PackageCheck,
  Sparkles,
  Trash2,
  Users,
} from 'lucide-react';
import type { GarmentItem } from '../../data/sampleGarments';
import { formatTempRange } from '../../data/plannerModels';
import {
  recomputePackingStats,
  type TravelPackingPlan,
} from '../../data/packingModels';
import {
  buildFoldedSuitcaseItems,
  computeSuitcaseVisualMetrics,
  type SuitcaseTagId,
} from './suitcaseHelpers';

const LazyTravelSuitcase3DCanvas = lazy(() => import('./TravelSuitcase3DCanvas'));

function supportsWebGL(): boolean {
  if (typeof document === 'undefined') return false;
  try {
    const canvas = document.createElement('canvas');
    return Boolean(canvas.getContext('webgl2') || canvas.getContext('webgl'));
  } catch {
    return false;
  }
}

class SuitcaseCanvasErrorBoundary extends Component<
  { fallback: ReactNode; children: ReactNode },
  { hasError: boolean }
> {
  state = { hasError: false };

  static getDerivedStateFromError(): { hasError: boolean } {
    return { hasError: true };
  }

  render() {
    if (this.state.hasError) {
      return this.props.fallback;
    }
    return this.props.children;
  }
}

interface TagConfig {
  id: SuitcaseTagId;
  title: string;
  subtitle: string;
  icon: typeof MapPin;
}

function Suitcase2DFallback({
  mode,
  plan,
  generatingDestination,
  checkedCount,
  totalCount,
  savedItemCount,
  tags,
  activeTag,
  onSelectTag,
  onOpenConfig,
}: {
  mode: 'empty' | 'generating' | 'open';
  plan: TravelPackingPlan | null;
  generatingDestination: string;
  checkedCount: number;
  totalCount: number;
  savedItemCount: number;
  tags: readonly TagConfig[];
  activeTag: SuitcaseTagId | null;
  onSelectTag: (tag: SuitcaseTagId) => void;
  onOpenConfig: () => void;
}) {
  if (mode === 'generating') {
    return (
      <div className="flex h-full min-h-[420px] flex-col items-center justify-center p-8 text-center">
        <div className="flex h-16 w-16 items-center justify-center rounded-3xl border border-terra/30 bg-terra-wash text-terra-ink shadow-xs">
          <Loader2 className="h-7 w-7 animate-spin" aria-hidden="true" />
        </div>
        <h2 className="mt-4 mb-1 font-serif text-2xl font-medium text-ink">
          AI Agent đang thiết kế Vali {generatingDestination || 'du lịch'}…
        </h2>
        <p className="m-0 max-w-md text-sm text-umber">
          Đang tra cứu bối cảnh địa danh, dự báo thời tiết thực tế và lọc tủ đồ theo concept bạn chọn.
        </p>
      </div>
    );
  }

  if (mode === 'empty' || !plan) {
    return (
      <div className="flex h-full min-h-[420px] flex-col items-center justify-center p-8 text-center">
        <button
          type="button"
          onClick={onOpenConfig}
          className="group flex flex-col items-center rounded-3xl border border-sand bg-surface/95 px-8 py-7 shadow-sm transition-all hover:border-terra/50 cursor-pointer"
        >
          <div className="flex h-16 w-16 items-center justify-center rounded-2xl bg-terra-wash text-terra-ink">
            <Luggage className="h-8 w-8" aria-hidden="true" />
          </div>
          <h2 className="mt-4 mb-1.5 font-serif text-2xl font-medium text-ink">
            Vali Du lịch AI Tiệm May
          </h2>
          <p className="m-0 max-w-sm text-sm text-umber">
            Nhập điểm đến, chọn concept chụp ảnh và nhu cầu riêng — AI sẽ mở vali gom gọn ít món nhất cho bạn.
          </p>
          <span className="btn-primary mt-5">
            <Compass className="h-4 w-4" aria-hidden="true" />
            <span>Mở vali xếp chuyến đi</span>
          </span>
        </button>
      </div>
    );
  }

  const pct = totalCount > 0 ? Math.round((checkedCount / totalCount) * 100) : 0;

  return (
    <div className="flex h-full min-h-[440px] flex-col justify-between p-6 sm:p-8">
      <div className="mx-auto w-full max-w-2xl rounded-3xl border border-sand bg-surface/95 p-6 shadow-sm">
        <div className="flex flex-wrap items-start justify-between gap-4">
          <div>
            <span className="inline-flex items-center gap-1.5 rounded-full border border-terra/25 bg-terra-wash px-3 py-1 text-xs font-medium text-terra-ink">
              <MapPin className="h-3.5 w-3.5" aria-hidden="true" />
              <span>
                {plan.destination}
                {plan.country ? `, ${plan.country}` : ''}
              </span>
            </span>
            <h2 className="mt-3 mb-1 font-serif text-2xl font-medium text-ink">
              Gom gọn {totalCount} món · Tiết kiệm {savedItemCount} món
            </h2>
            <p className="m-0 text-xs text-umber">
              Đã xếp vào vali {checkedCount}/{totalCount} món ({pct}%)
            </p>
          </div>
          <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-stone text-terra-ink">
            <Luggage className="h-6 w-6" aria-hidden="true" />
          </div>
        </div>

        <div className="mt-4 h-2 w-full overflow-hidden rounded-full bg-stone">
          <div
            className="h-full rounded-full bg-sage transition-all duration-300"
            style={{ width: `${pct}%` }}
          />
        </div>

        <div className="mt-6 grid grid-cols-1 gap-3 sm:grid-cols-2">
          {tags.map((tag) => {
            const Icon = tag.icon;
            const selected = activeTag === tag.id;
            return (
              <button
                key={tag.id}
                type="button"
                onClick={() => onSelectTag(tag.id)}
                className={`flex min-h-[60px] items-center gap-3 rounded-2xl border px-4 py-3 text-left transition-all cursor-pointer ${
                  selected
                    ? 'border-espresso bg-espresso text-alabaster shadow-xs'
                    : 'border-sand bg-alabaster text-ink hover:border-terra/50 hover:bg-stone/60'
                }`}
              >
                <span
                  className={`flex h-10 w-10 shrink-0 items-center justify-center rounded-xl ${
                    selected ? 'bg-alabaster/15 text-alabaster' : 'bg-terra-wash text-terra-ink'
                  }`}
                >
                  <Icon className="h-4 w-4" aria-hidden="true" />
                </span>
                <span className="min-w-0">
                  <span className="block truncate text-sm font-semibold">{tag.title}</span>
                  <span
                    className={`block truncate text-xs ${
                      selected ? 'text-alabaster/80' : 'text-umber'
                    }`}
                  >
                    {tag.subtitle}
                  </span>
                </span>
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}

export function TravelSuitcaseStage({
  plan,
  isGenerating,
  generatingDestination,
  selectedDayIndex,
  itemsById,
  activeTag,
  onSelectTag,
  onOpenConfig,
  onDeletePlan,
}: {
  plan: TravelPackingPlan | null;
  isGenerating: boolean;
  generatingDestination: string;
  selectedDayIndex: number;
  itemsById: ReadonlyMap<string, GarmentItem>;
  activeTag: SuitcaseTagId | null;
  onSelectTag: (tag: SuitcaseTagId) => void;
  onOpenConfig: () => void;
  onDeletePlan: () => void;
}) {
  const prefersReduced = Boolean(useReducedMotion());
  const [canUseWebGL, setCanUseWebGL] = useState(false);
  const [isLidOpen, setIsLidOpen] = useState(true);
  const [tagsVisible, setTagsVisible] = useState(false);

  const prevGeneratingRef = useRef(false);
  const tagElementsRef = useRef<Record<SuitcaseTagId, HTMLButtonElement | null>>({
    journey: null,
    days: null,
    packing: null,
    room: null,
  });

  useEffect(() => {
    setCanUseWebGL(supportsWebGL());
  }, []);

  // Automatically open lid when plan is ready or finishes generating
  useEffect(() => {
    if (isGenerating) {
      setIsLidOpen(false);
      setTagsVisible(false);
      prevGeneratingRef.current = true;
      return;
    }
    if (plan) {
      if (prevGeneratingRef.current || !isLidOpen) {
        setIsLidOpen(true);
      }
      prevGeneratingRef.current = false;
    } else {
      setTagsVisible(false);
      prevGeneratingRef.current = false;
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [isGenerating, plan?.createdAt]);

  const mode: 'empty' | 'generating' | 'open' = isGenerating
    ? 'generating'
    : plan
      ? 'open'
      : 'empty';

  const stats = useMemo(
    () =>
      plan
        ? recomputePackingStats(plan.days, plan.checkedItemIds, itemsById)
        : {
            packedItemIds: [],
            checkedItemIds: [],
            totalOutfitSlots: 0,
            savedItemCount: 0,
            wearDaysById: new Map<string, number>(),
          },
    [plan, itemsById],
  );

  const packedIds =
    plan && stats.packedItemIds.length > 0
      ? stats.packedItemIds
      : plan?.packedItemIds ?? [];

  const visualMetrics = useMemo(
    () => computeSuitcaseVisualMetrics(packedIds, stats.checkedItemIds),
    [packedIds, stats.checkedItemIds],
  );

  const activeDay =
    plan && selectedDayIndex >= 0 && selectedDayIndex < plan.days.length
      ? plan.days[selectedDayIndex]
      : plan?.days[0] ?? null;

  const foldedItems = useMemo(
    () =>
      buildFoldedSuitcaseItems(
        packedIds,
        stats.checkedItemIds,
        itemsById,
        activeDay?.look.itemIds ?? [],
      ),
    [packedIds, stats.checkedItemIds, itemsById, activeDay?.look.itemIds],
  );

  const tempLabel = activeDay?.weather ? formatTempRange(activeDay.weather) : null;
  const conceptLabel = plan?.concepts[0] ?? null;
  const displayDestination = isGenerating
    ? generatingDestination.trim() || 'Chuyến đi mới'
    : plan?.destination ?? 'Chuyến đi mới';

  const tags: readonly TagConfig[] = useMemo(
    () => [
      {
        id: 'journey',
        title: 'Hành trình & AI',
        subtitle: plan?.agentSteps.length
          ? `${plan.agentSteps.length} bước suy luận`
          : 'Bối cảnh điểm đến',
        icon: Sparkles,
      },
      {
        id: 'days',
        title: 'Lịch đồ từng ngày',
        subtitle: plan
          ? `Ngày ${selectedDayIndex + 1}/${plan.days.length}`
          : 'Chọn ngày',
        icon: CalendarDays,
      },
      {
        id: 'packing',
        title: 'Ngăn xếp đồ',
        subtitle: `${visualMetrics.checkedCount}/${visualMetrics.totalCount} món đã bỏ`,
        icon: CheckSquare,
      },
      {
        id: 'room',
        title: 'Mời bạn duyệt đồ',
        subtitle: 'Mở phòng chung + QR',
        icon: Users,
      },
    ],
    [plan, selectedDayIndex, visualMetrics.checkedCount, visualMetrics.totalCount],
  );

  const show3D = canUseWebGL && !prefersReduced;

  const loading3DNode = (
    <div className="flex h-full min-h-[420px] flex-col items-center justify-center p-8 text-center">
      <Loader2 className="h-7 w-7 animate-spin text-terra-ink" aria-hidden="true" />
      <p className="mt-3 mb-0 text-xs font-medium text-umber">
        Đang chuẩn bị sân khấu Vali 3D…
      </p>
    </div>
  );

  const fallbackNode = (
    <Suitcase2DFallback
      mode={mode}
      plan={plan}
      generatingDestination={displayDestination}
      checkedCount={visualMetrics.checkedCount}
      totalCount={visualMetrics.totalCount}
      savedItemCount={stats.savedItemCount}
      tags={tags}
      activeTag={activeTag}
      onSelectTag={onSelectTag}
      onOpenConfig={onOpenConfig}
    />
  );

  return (
    <div className="space-y-3">
      <div className="relative flex flex-col overflow-hidden rounded-[32px] border border-sand bg-surface min-h-[500px] lg:h-[calc(100vh-230px)] lg:min-h-[550px] lg:max-h-[720px]">
        {/* Warm Atelier Studio Backdrop */}
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-0 bg-[radial-gradient(circle_at_50%_46%,rgba(255,250,242,0.98)_0%,rgba(241,233,220,0.88)_58%,rgba(232,221,206,0.92)_100%)]"
        />

        {/* Top Studio Bar (non-overlapping on both mobile & desktop) */}
        <div className="relative z-20 flex flex-wrap items-center justify-between gap-2 px-4 pt-4 sm:px-6 sm:pt-5">
          <div className="flex flex-wrap items-center gap-2">
            {mode === 'open' && plan ? (
              <div className="inline-flex flex-wrap items-center gap-2 rounded-full border border-sand bg-surface/95 px-4 py-2 text-xs font-medium text-ink shadow-xs backdrop-blur-xs">
                <MapPin className="h-3.5 w-3.5 text-terra-ink" aria-hidden="true" />
                <span className="font-semibold">{plan.destination}</span>
                <span className="text-sand" aria-hidden="true">
                  ·
                </span>
                <span className="tabular-nums text-umber">
                  Gom {visualMetrics.totalCount} món
                </span>
                <span className="text-sand" aria-hidden="true">
                  ·
                </span>
                <span className="font-semibold text-sage tabular-nums">
                  Tiết kiệm {stats.savedItemCount} món
                </span>
              </div>
            ) : mode === 'generating' ? (
              <div className="inline-flex items-center gap-2 rounded-full border border-terra/35 bg-terra-wash/95 px-4 py-2 text-xs font-medium text-terra-ink shadow-xs">
                <Loader2 className="h-3.5 w-3.5 animate-spin" aria-hidden="true" />
                <span>AI Agent đang xếp Vali {displayDestination}…</span>
              </div>
            ) : (
              <div className="inline-flex items-center gap-2 rounded-full border border-sand bg-surface/95 px-4 py-2 text-xs font-medium text-umber shadow-xs">
                <Luggage className="h-3.5 w-3.5 text-terra-ink" aria-hidden="true" />
                <span>Chạm vào chiếc vali để bắt đầu xếp đồ</span>
              </div>
            )}

            {show3D && mode === 'open' && isLidOpen && (
              <span className="hidden rounded-full border border-sand/80 bg-surface/85 px-3 py-1.5 text-[11px] text-umber md:inline-flex">
                Kéo chuột để xoay ngắm vali
              </span>
            )}
          </div>

          {/* Right Control Bar (when trip exists) */}
          {mode === 'open' && plan && (
            <div className="flex flex-wrap items-center gap-2">
              {show3D && (
                <button
                  type="button"
                  onClick={() => setIsLidOpen((v) => !v)}
                  className="btn-secondary !min-h-[44px] !bg-surface/95 !px-3.5 text-xs shadow-xs"
                >
                  <PackageCheck className="h-3.5 w-3.5 text-terra-ink" aria-hidden="true" />
                  <span>{isLidOpen ? 'Đóng nắp' : 'Mở nắp'}</span>
                </button>
              )}
              <button
                type="button"
                onClick={onOpenConfig}
                className="btn-secondary !min-h-[44px] !bg-surface/95 !px-3.5 text-xs shadow-xs"
              >
                <Compass className="h-3.5 w-3.5 text-terra-ink" aria-hidden="true" />
                <span>Đổi chuyến đi</span>
              </button>
              <button
                type="button"
                onClick={onDeletePlan}
                aria-label="Xóa vali du lịch hiện tại"
                className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-surface/95 text-umber shadow-xs transition-colors hover:bg-danger-bg hover:text-danger cursor-pointer"
              >
                <Trash2 className="h-4 w-4" aria-hidden="true" />
              </button>
            </div>
          )}
        </div>

        {/* 3D Canvas or Fallback */}
        <div className="relative flex-1 min-h-[430px] w-full">
          {show3D ? (
            <SuitcaseCanvasErrorBoundary fallback={fallbackNode}>
              <Suspense fallback={loading3DNode}>
                <LazyTravelSuitcase3DCanvas
                  mode={mode}
                  isLidOpen={isLidOpen}
                  drawerOpen={Boolean(activeTag)}
                  activeTag={activeTag}
                  destination={displayDestination}
                  country={plan?.country ?? null}
                  tempLabel={tempLabel}
                  conceptLabel={conceptLabel}
                  foldedItems={foldedItems}
                  checkedCount={visualMetrics.checkedCount}
                  totalCount={visualMetrics.totalCount}
                  strapTightness={visualMetrics.strapTightness}
                  tagElementsRef={tagElementsRef}
                  onClickClosedSuitcase={onOpenConfig}
                  onSelectTag={onSelectTag}
                  onLidOpenRatioChange={setTagsVisible}
                />
              </Suspense>
            </SuitcaseCanvasErrorBoundary>
          ) : (
            fallbackNode
          )}

          {/* 4 Floating Projected Tags on Desktop / Tablet (>= sm) */}
          {show3D && mode === 'open' && (
            <div
              className={`pointer-events-none absolute inset-0 z-10 hidden sm:block transition-opacity duration-300 ${
                tagsVisible ? 'opacity-100' : 'opacity-0'
              }`}
              aria-hidden={!tagsVisible}
            >
              {tags.map((tag) => {
                const Icon = tag.icon;
                const selected = activeTag === tag.id;
                return (
                  <button
                    key={tag.id}
                    ref={(el) => {
                      tagElementsRef.current[tag.id] = el;
                    }}
                    type="button"
                    tabIndex={tagsVisible ? 0 : -1}
                    onClick={() => onSelectTag(tag.id)}
                    className={`${
                      tagsVisible ? 'pointer-events-auto' : 'pointer-events-none'
                    } absolute left-0 top-0 flex min-h-[44px] items-center gap-2.5 rounded-2xl border px-3.5 py-2 text-left shadow-md backdrop-blur-sm transition-colors cursor-pointer ${
                      selected
                        ? 'border-espresso bg-espresso text-alabaster ring-2 ring-terra/45'
                        : 'border-sand/90 bg-surface/95 text-ink hover:border-terra hover:bg-terra-wash'
                    }`}
                    style={{
                      transform: 'translate3d(-999px, -999px, 0)',
                    }}
                  >
                    <span
                      className={`flex h-7 w-7 shrink-0 items-center justify-center rounded-xl ${
                        selected
                          ? 'bg-alabaster/15 text-alabaster'
                          : 'bg-terra-wash text-terra-ink'
                      }`}
                    >
                      <Icon className="h-3.5 w-3.5" aria-hidden="true" />
                    </span>
                    <span className="min-w-0">
                      <span className="block whitespace-nowrap text-xs font-semibold leading-tight">
                        {tag.title}
                      </span>
                      <span
                        className={`block whitespace-nowrap text-[11px] leading-tight tabular-nums ${
                          selected ? 'text-alabaster/80' : 'text-umber'
                        }`}
                      >
                        {tag.subtitle}
                      </span>
                    </span>
                  </button>
                );
              })}
            </div>
          )}
        </div>

        {/* Empty-state Bottom CTA Overlay (WebGL mode) */}
        {show3D && mode === 'empty' && (
          <div className="pointer-events-none absolute inset-x-0 bottom-5 z-20 flex justify-center px-4">
            <button
              type="button"
              onClick={onOpenConfig}
              className="pointer-events-auto btn-primary shadow-md"
            >
              <Compass className="h-4 w-4" aria-hidden="true" />
              <span>Mở vali xếp chuyến đi</span>
            </button>
          </div>
        )}
      </div>

      {/* Mobile 2x2 Tag Dock (< sm) so tags never overlap on 390px screens */}
      {show3D && mode === 'open' && (
        <div className="grid grid-cols-2 gap-2.5 sm:hidden">
          {tags.map((tag) => {
            const Icon = tag.icon;
            const selected = activeTag === tag.id;
            return (
              <button
                key={tag.id}
                type="button"
                onClick={() => onSelectTag(tag.id)}
                className={`flex min-h-[54px] items-center gap-2.5 rounded-2xl border px-3 py-2.5 text-left transition-colors cursor-pointer ${
                  selected
                    ? 'border-espresso bg-espresso text-alabaster'
                    : 'border-sand bg-surface text-ink'
                }`}
              >
                <span
                  className={`flex h-8 w-8 shrink-0 items-center justify-center rounded-xl ${
                    selected ? 'bg-alabaster/15 text-alabaster' : 'bg-terra-wash text-terra-ink'
                  }`}
                >
                  <Icon className="h-4 w-4" aria-hidden="true" />
                </span>
                <span className="min-w-0">
                  <span className="block truncate text-xs font-semibold">{tag.title}</span>
                  <span
                    className={`block truncate text-[11px] tabular-nums ${
                      selected ? 'text-alabaster/80' : 'text-umber'
                    }`}
                  >
                    {tag.subtitle}
                  </span>
                </span>
              </button>
            );
          })}
        </div>
      )}
    </div>
  );
}
