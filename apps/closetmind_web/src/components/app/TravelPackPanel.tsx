import { useEffect, useMemo, useRef, useState } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { CollapsiblePanel, ShimmerCta } from '../motion/AtelierMotion';
import {
  ArrowRight,
  CalendarDays,
  Check,
  CheckSquare,
  ChevronDown,
  ExternalLink,
  Loader2,
  Luggage,
  MapPin,
  Shirt,
  Sparkles,
  Users,
  X,
} from 'lucide-react';
import type { GarmentItem } from '../../data/sampleGarments';
import { resolveGarmentImageUrl } from '../../data/wardrobeRepo';
import { ALL_CATEGORY, categoryLabel } from '../../data/wardrobeCatalog';
import {
  formatTempRange,
  formatVietnameseDayLabel,
  isOutfitLiked,
  type StyleMemory,
  type WeeklyDayPlan,
} from '../../data/plannerModels';
import {
  PACKING_MODE_LABELS,
  recomputePackingStats,
  travelOccasionLabel,
  type TravelPackingPlan,
} from '../../data/packingModels';
import { PlannerMagazinePage } from './PlannerMagazinePage';
import {
  AiUnderstoodBar,
  ExhaustedRotationBanner,
  MissingItemsCard,
} from './FashionAiFeedback';
import type { MissingItemAlert } from '../../data/fashionAiModels';
import type { SuitcaseTagId } from './suitcaseHelpers';

function stepBadgeMeta(status: string): { label: string; cls: string } {
  switch (status) {
    case 'ok':
      return {
        label: 'Trực tiếp',
        cls: 'border-sage/30 bg-sage-mist text-sage',
      };
    case 'cached':
      return {
        label: 'Bộ nhớ đệm',
        cls: 'border-terra/30 bg-terra-wash text-terra-ink',
      };
    default:
      return {
        label: 'Dự phòng',
        cls: 'border-sand bg-stone text-umber',
      };
  }
}

const DRAWER_TABS: readonly {
  id: SuitcaseTagId;
  shortLabel: string;
  fullTitle: string;
  icon: typeof MapPin;
}[] = [
  { id: 'journey', shortLabel: 'Cẩm nang', fullTitle: 'Cẩm nang điểm đến', icon: MapPin },
  { id: 'days', shortLabel: 'Lịch ngày', fullTitle: 'Lịch đồ từng ngày', icon: CalendarDays },
  { id: 'packing', shortLabel: 'Xếp đồ', fullTitle: 'Ngăn xếp đồ', icon: CheckSquare },
  { id: 'room', shortLabel: 'Phòng chung', fullTitle: 'Mời bạn duyệt đồ', icon: Users },
];

export function TravelPackPanel({
  activeTag,
  onSelectTag,
  onClose,
  plan,
  selectedDayIndex,
  flipDirection,
  flipVersion,
  wardrobeItems,
  itemsById,
  memory,
  isSwapping,
  isMutating,
  isOpeningRoom,
  onSelectDay,
  onOpenConfig,
  onToggleCheckedItem,
  onOpenRoomWithTrip,
  onAskFriendsThisLook,
  onSwapDay,
  onMarkWorn,
  onToggleLike,
  onSendToTryOn,
  onReplaceGarment,
  onAddGarment,
  onRemoveGarment,
  onCommitInlineEdits,
  onCancelInlineEdits,
  understood = [],
  missingItems = [],
  isDayExhausted = false,
  onResetDaySwap,
}: {
  activeTag: SuitcaseTagId | null;
  onSelectTag: (tag: SuitcaseTagId) => void;
  onClose: () => void;
  plan: TravelPackingPlan;
  selectedDayIndex: number;
  flipDirection: 1 | -1;
  flipVersion: number;
  wardrobeItems: readonly GarmentItem[];
  itemsById: ReadonlyMap<string, GarmentItem>;
  memory: StyleMemory;
  isSwapping: boolean;
  isMutating: boolean;
  isOpeningRoom: boolean;
  onSelectDay: (idx: number) => void;
  onOpenConfig: () => void;
  onToggleCheckedItem: (itemId: string) => void;
  onOpenRoomWithTrip: () => void;
  onAskFriendsThisLook: () => void;
  onSwapDay: () => void;
  onMarkWorn: () => void;
  onToggleLike: () => void;
  onSendToTryOn: () => void;
  onReplaceGarment: (oldId: string, newId: string) => void;
  onAddGarment: (garmentId: string) => void;
  onRemoveGarment: (garmentId: string) => void;
  onCommitInlineEdits: () => void;
  onCancelInlineEdits: () => void;
  understood?: readonly string[];
  missingItems?: readonly MissingItemAlert[];
  isDayExhausted?: boolean;
  onResetDaySwap?: () => void;
}) {
  const prefersReduced = useReducedMotion();
  const [categoryFilter, setCategoryFilter] = useState<string>(ALL_CATEGORY);
  const [stepsOpen, setStepsOpen] = useState(false);

  const prevTagIndexRef = useRef(0);
  const [tabDir, setTabDir] = useState<1 | -1>(1);

  useEffect(() => {
    if (!activeTag) {
      setStepsOpen(false);
      return;
    }
    const nextIdx = DRAWER_TABS.findIndex((t) => t.id === activeTag);
    if (nextIdx >= 0 && nextIdx !== prevTagIndexRef.current) {
      setTabDir(nextIdx > prevTagIndexRef.current ? 1 : -1);
      prevTagIndexRef.current = nextIdx;
    }
  }, [activeTag]);

  useEffect(() => {
    if (!activeTag) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [activeTag, onClose]);

  const stats = useMemo(
    () => recomputePackingStats(plan.days, plan.checkedItemIds, itemsById),
    [plan.days, plan.checkedItemIds, itemsById],
  );

  const packedIds = stats.packedItemIds.length > 0 ? stats.packedItemIds : plan.packedItemIds;
  const checkedSet = useMemo(() => new Set(stats.checkedItemIds), [stats.checkedItemIds]);
  const packedProgressPct =
    packedIds.length > 0 ? Math.round((checkedSet.size / packedIds.length) * 100) : 0;

  const availableCategories = useMemo(() => {
    const set = new Set<string>();
    for (const id of packedIds) {
      const g = itemsById.get(id);
      if (g) set.add(g.category);
    }
    return [ALL_CATEGORY, ...Array.from(set)];
  }, [packedIds, itemsById]);

  useEffect(() => {
    if (!availableCategories.includes(categoryFilter)) {
      setCategoryFilter(ALL_CATEGORY);
    }
  }, [availableCategories, categoryFilter]);

  const filteredPackedIds = useMemo(() => {
    if (categoryFilter === ALL_CATEGORY) return packedIds;
    return packedIds.filter((id) => itemsById.get(id)?.category === categoryFilter);
  }, [packedIds, itemsById, categoryFilter]);

  const currentDay: WeeklyDayPlan | null =
    selectedDayIndex >= 0 && selectedDayIndex < plan.days.length
      ? plan.days[selectedDayIndex]
      : null;

  const activeMeta = DRAWER_TABS.find((t) => t.id === activeTag) ?? DRAWER_TABS[0];
  const drawerWidthClass = activeTag === 'days' ? 'max-w-2xl' : 'max-w-md';

  return (
    <AnimatePresence>
      {activeTag && (
        <div
          className="fixed inset-0 z-40 flex justify-end"
          role="dialog"
          aria-modal="true"
          aria-labelledby="suitcase-drawer-title"
        >
          {/* Light Backdrop keeping the 3D suitcase visible on the left */}
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: prefersReduced ? 0 : 0.18 }}
            onClick={onClose}
            className="fixed inset-0 bg-ink/20 backdrop-blur-[1px]"
          />

          {/* Slide-over Right Drawer */}
          <motion.aside
            initial={prefersReduced ? { opacity: 0 } : { x: '100%' }}
            animate={prefersReduced ? { opacity: 1 } : { x: 0 }}
            exit={prefersReduced ? { opacity: 0 } : { x: '100%' }}
            transition={{
              duration: prefersReduced ? 0.1 : 0.28,
              ease: [0.22, 1, 0.36, 1],
            }}
            className={`relative z-10 flex h-full w-full ${drawerWidthClass} flex-col border-l border-sand bg-alabaster shadow-2xl`}
          >
            {/* Sticky Drawer Header + 4-Tag Switcher */}
            <header className="shrink-0 border-b border-sand bg-surface px-5 pt-4 pb-3.5 sm:px-6">
              <div className="flex items-start justify-between gap-3">
                <div className="min-w-0">
                  <p className="m-0 text-[11px] font-semibold tracking-[0.14em] text-terra-ink uppercase">
                    Vali {plan.destination}
                  </p>
                  <h2
                    id="suitcase-drawer-title"
                    className="mt-0.5 mb-0 truncate font-serif text-xl font-medium text-ink"
                  >
                    {activeMeta.fullTitle}
                  </h2>
                </div>
                <button
                  type="button"
                  onClick={onClose}
                  aria-label="Đóng khung chi tiết"
                  className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-sand bg-alabaster text-ink transition-colors hover:bg-stone active:scale-[0.97] cursor-pointer"
                >
                  <X className="h-4 w-4" aria-hidden="true" />
                </button>
              </div>

              {/* Quick Tab Switcher with Gliding Pill */}
              <div
                role="tablist"
                aria-label="Chuyển mục trong vali"
                className="mt-3 flex gap-1.5 overflow-x-auto pb-0.5 no-scrollbar"
              >
                {DRAWER_TABS.map((tab) => {
                  const Icon = tab.icon;
                  const selected = tab.id === activeTag;
                  return (
                    <button
                      key={tab.id}
                      type="button"
                      role="tab"
                      aria-selected={selected}
                      onClick={() => onSelectTag(tab.id)}
                      className={`relative inline-flex min-h-[38px] shrink-0 items-center gap-1.5 rounded-full border px-3 text-xs font-medium transition-colors active:scale-[0.97] cursor-pointer ${
                        selected
                          ? 'border-espresso text-alabaster'
                          : 'border-sand bg-alabaster text-umber hover:bg-stone hover:text-ink'
                      }`}
                    >
                      {selected && (
                        <motion.span
                          layoutId="suitcase-drawer-tab-pill"
                          transition={
                            prefersReduced
                              ? { duration: 0 }
                              : { type: 'spring', stiffness: 460, damping: 36 }
                          }
                          className="absolute inset-0 rounded-full bg-espresso"
                          aria-hidden="true"
                        />
                      )}
                      <Icon className="relative z-10 h-3.5 w-3.5" aria-hidden="true" />
                      <span className="relative z-10">{tab.shortLabel}</span>
                    </button>
                  );
                })}
              </div>
            </header>

            {/* Scrollable Body with Smooth Directional Tab Transition */}
            <div className="flex-1 overflow-y-auto overflow-x-hidden px-5 py-5 sm:px-6">
              <AnimatePresence mode="wait" initial={false}>
                <motion.div
                  key={activeTag}
                  initial={prefersReduced ? { opacity: 0 } : { opacity: 0, x: tabDir * 14 }}
                  animate={{ opacity: 1, x: 0 }}
                  exit={prefersReduced ? { opacity: 0 } : { opacity: 0, x: -tabDir * 10 }}
                  transition={{
                    duration: prefersReduced ? 0.1 : 0.19,
                    ease: [0.23, 1, 0.32, 1],
                  }}
                >
                  {activeTag === 'journey' && (
                    <div className="space-y-4">
                      <AiUnderstoodBar items={understood} />
                      <MissingItemsCard items={missingItems} />
                      {/* Destination Intro & General Fashion Notes */}
                      <section className="rounded-3xl border border-sand bg-surface p-5">
                        <div className="flex flex-wrap items-center gap-2">
                          <span className="inline-flex items-center gap-1.5 rounded-full border border-terra/25 bg-terra-wash px-3 py-1 text-xs font-medium text-terra-ink">
                            <MapPin className="h-3.5 w-3.5" aria-hidden="true" />
                            <span>
                              {plan.destination}
                              {plan.country ? `, ${plan.country}` : ''}
                            </span>
                          </span>
                          <span className="rounded-full border border-sand bg-alabaster px-2.5 py-0.5 text-[11px] font-medium text-umber tabular-nums">
                            {plan.days.length} ngày
                          </span>
                          <span className="rounded-full border border-sand bg-alabaster px-2.5 py-0.5 text-[11px] font-medium text-umber">
                            {PACKING_MODE_LABELS[plan.packingMode]}
                          </span>
                        </div>

                        <p className="mt-3 mb-0 text-sm leading-relaxed text-ink">
                          {plan.vibeSummary}
                        </p>

                        {(plan.concepts.length > 0 || plan.userNeeds) && (
                          <div className="mt-3.5 flex flex-wrap items-center gap-1.5">
                            {plan.concepts.map((c) => (
                              <span
                                key={c}
                                className="rounded-full border border-sand bg-alabaster px-3 py-1 text-xs font-medium text-ink"
                              >
                                {c}
                              </span>
                            ))}
                            {plan.userNeeds && (
                              <span className="text-xs text-umber">· {plan.userNeeds}</span>
                            )}
                          </div>
                        )}

                        {plan.dressEtiquette && (
                          <p className="mt-3.5 mb-0 rounded-2xl border border-sand/80 bg-stone/60 px-4 py-2.5 text-xs leading-relaxed text-umber">
                            <strong className="text-ink">Lưu ý trang phục:</strong>{' '}
                            {plan.dressEtiquette}
                          </p>
                        )}

                        {plan.travelProfile && (
                          <div className="mt-3.5 rounded-2xl border border-sand/80 bg-alabaster p-3.5 space-y-2 text-xs">
                            <p className="m-0 font-semibold text-ink">
                              Cẩm nang điểm đến 5 chiều
                            </p>
                            {plan.travelProfile.climateNuance && (
                              <p className="m-0 text-umber">
                                <strong className="text-ink">Khí hậu &amp; độ ẩm:</strong>{' '}
                                {plan.travelProfile.climateNuance}
                              </p>
                            )}
                            {plan.travelProfile.terrainAndFootwear && (
                              <p className="m-0 text-umber">
                                <strong className="text-ink">Địa hình &amp; giày:</strong>{' '}
                                {plan.travelProfile.terrainAndFootwear}
                              </p>
                            )}
                            {plan.travelProfile.culturalDressCode && (
                              <p className="m-0 text-umber">
                                <strong className="text-ink">Văn hóa mặc:</strong>{' '}
                                {plan.travelProfile.culturalDressCode}
                              </p>
                            )}
                            {plan.travelProfile.photoPalette.length > 0 && (
                              <div className="flex flex-wrap items-center gap-1.5 pt-0.5">
                                <span className="font-semibold text-ink">Bảng màu lên ảnh:</span>
                                {plan.travelProfile.photoPalette.map((color) => (
                                  <span
                                    key={color}
                                    className="rounded-full border border-sand bg-surface px-2.5 py-0.5 text-[11px] text-ink"
                                  >
                                    {color}
                                  </span>
                                ))}
                              </div>
                            )}
                            {plan.travelProfile.essentialHints.length > 0 && (
                              <ul className="m-0 list-disc space-y-0.5 pl-4 text-umber">
                                {plan.travelProfile.essentialHints.map((hint) => (
                                  <li key={hint}>{hint}</li>
                                ))}
                              </ul>
                            )}
                          </div>
                        )}

                        {plan.packingTips.length > 0 && (
                          <ul className="mt-3.5 mb-0 list-disc space-y-1.5 rounded-2xl border border-sand/80 bg-alabaster py-3 pr-4 pl-7 text-xs leading-relaxed text-umber">
                            {plan.packingTips.map((tip) => (
                              <li key={tip}>{tip}</li>
                            ))}
                          </ul>
                        )}

                        {plan.sources.length > 0 && (
                          <div className="mt-3.5 flex flex-wrap items-center gap-2">
                            <span className="text-xs text-umber">Nguồn tham khảo:</span>
                            {plan.sources.map((src) => (
                              <a
                                key={src.url}
                                href={src.url}
                                target="_blank"
                                rel="noopener noreferrer"
                                className="inline-flex items-center gap-1 rounded-full border border-sand bg-alabaster px-2.5 py-1 text-xs font-medium text-terra-ink no-underline transition-colors hover:bg-stone"
                              >
                                <span className="max-w-[180px] truncate">{src.title}</span>
                                <ExternalLink className="h-3 w-3 shrink-0" aria-hidden="true" />
                              </a>
                            ))}
                          </div>
                        )}
                      </section>

                      {/* Per-Day Fashion Notes */}
                      <section className="rounded-3xl border border-sand bg-surface p-5">
                        <h3 className="m-0 font-serif text-lg font-medium text-ink">
                          Ghi chú thời trang từng ngày
                        </h3>
                        <p className="mt-1 mb-0 text-xs text-umber">
                          Gợi ý chất liệu, phom dáng và lưu ý theo thời tiết từng buổi.
                        </p>

                        <div className="mt-3.5 space-y-2.5">
                          {plan.days.map((dayItem, idx) => {
                            const label = formatVietnameseDayLabel(dayItem.date);
                            const occText = travelOccasionLabel(dayItem.occasion);
                            const badges = dayItem.look.styleBadges ?? [];
                            return (
                              <div
                                key={dayItem.date}
                                className="rounded-2xl border border-sand/85 bg-alabaster p-3.5"
                              >
                                <div className="flex flex-wrap items-center justify-between gap-2">
                                  <div className="flex flex-wrap items-center gap-1.5">
                                    <span className="text-xs font-semibold text-ink">
                                      Ngày {idx + 1} · {label.shortDate}
                                    </span>
                                    <span className="rounded-full border border-sand bg-surface px-2 py-0.5 text-[11px] font-medium text-umber">
                                      {occText}
                                    </span>
                                    {dayItem.weather && (
                                      <span className="rounded-full border border-sage/30 bg-sage-mist px-2 py-0.5 text-[11px] font-medium text-sage tabular-nums">
                                        {formatTempRange(dayItem.weather)}
                                      </span>
                                    )}
                                  </div>
                                  <button
                                    type="button"
                                    onClick={() => {
                                      onSelectDay(idx);
                                      onSelectTag('days');
                                    }}
                                    className="inline-flex min-h-[32px] items-center gap-1 rounded-full px-2.5 text-xs font-semibold text-terra-ink transition-colors hover:bg-terra-wash cursor-pointer"
                                  >
                                    <span>Xem bộ đồ</span>
                                    <ArrowRight className="h-3 w-3" aria-hidden="true" />
                                  </button>
                                </div>

                                {dayItem.note && (
                                  <p className="mt-1.5 mb-0 text-xs font-medium text-terra-ink">
                                    Ghi chú riêng: {dayItem.note}
                                  </p>
                                )}

                                <p className="mt-1.5 mb-0 text-xs leading-relaxed text-umber">
                                  {dayItem.look.explanation}
                                </p>

                                {badges.length > 0 && (
                                  <div className="mt-2 flex flex-wrap gap-1.5">
                                    {badges.slice(0, 3).map((b) => (
                                      <span
                                        key={b}
                                        className="rounded-full border border-sand bg-surface px-2 py-0.5 text-[11px] text-umber"
                                      >
                                        {b}
                                      </span>
                                    ))}
                                  </div>
                                )}
                              </div>
                            );
                          })}
                        </div>
                      </section>

                      <button
                        type="button"
                        onClick={onOpenConfig}
                        className="btn-secondary w-full !min-h-[44px] text-xs"
                      >
                        Tùy chỉnh lại điểm đến & nhu cầu
                      </button>

                      {/* Discrete Collapsible AI Trace at the Very Bottom (for Judge Q&A) */}
                      {plan.agentSteps.length > 0 && (
                        <div className="rounded-2xl border border-sand/70 bg-surface/80">
                          <button
                            type="button"
                            onClick={() => setStepsOpen((v) => !v)}
                            aria-expanded={stepsOpen}
                            className="flex min-h-[44px] w-full items-center justify-between gap-2 px-4 py-2 text-left text-xs font-medium text-umber hover:text-ink cursor-pointer"
                          >
                            <span className="flex items-center gap-1.5">
                              <Sparkles className="h-3.5 w-3.5 text-terra-ink" aria-hidden="true" />
                              <span>Xem quy trình AI xử lý</span>
                            </span>
                            <ChevronDown
                              className={`h-4 w-4 transition-transform ${
                                stepsOpen ? 'rotate-180' : ''
                              }`}
                              aria-hidden="true"
                            />
                          </button>

                          <CollapsiblePanel open={stepsOpen}>
                            <ol className="m-0 list-none space-y-2.5 border-t border-sand/80 px-4 py-3">
                              {plan.agentSteps.map((step, index) => {
                                const badge = stepBadgeMeta(step.status);
                                return (
                                  <li
                                    key={`${step.toolName}-${index}`}
                                    className="rounded-xl border border-sand/80 bg-alabaster p-3 text-xs"
                                  >
                                    <div className="flex flex-wrap items-center justify-between gap-2">
                                      <p className="m-0 font-semibold text-ink">
                                        {index + 1}. {step.titleVi}
                                      </p>
                                      <div className="flex items-center gap-1.5 tabular-nums">
                                        <span
                                          className={`rounded-full border px-2 py-0.5 text-[11px] font-medium ${badge.cls}`}
                                        >
                                          {badge.label}
                                        </span>
                                        {step.latencyMs > 0 && (
                                          <span className="text-[11px] text-umber">
                                            {step.latencyMs} ms
                                          </span>
                                        )}
                                      </div>
                                    </div>
                                    <p className="mt-1 mb-0 leading-relaxed text-umber">
                                      {step.summaryVi}
                                    </p>
                                  </li>
                                );
                              })}
                            </ol>
                          </CollapsiblePanel>
                        </div>
                      )}
                    </div>
                  )}

                  {activeTag === 'days' && (
                    <div className="space-y-4">
                      <div
                        role="tablist"
                        aria-label="Chọn ngày trong chuyến đi"
                        className="flex gap-2 overflow-x-auto pb-1 no-scrollbar"
                      >
                        {plan.days.map((dayItem, idx) => {
                          const selected = idx === selectedDayIndex;
                          const label = formatVietnameseDayLabel(dayItem.date);
                          const dayWorn = Boolean(dayItem.wornAt);
                          return (
                            <button
                              key={dayItem.date}
                              type="button"
                              role="tab"
                              aria-selected={selected}
                              onClick={() => onSelectDay(idx)}
                              className={`relative flex min-h-[60px] min-w-[96px] shrink-0 flex-col justify-between rounded-2xl border px-3 py-2 text-left transition-colors active:scale-[0.97] cursor-pointer ${
                                selected
                                  ? 'border-espresso text-alabaster'
                                  : 'border-sand bg-surface text-ink hover:border-terra/50 hover:bg-stone/50'
                              }`}
                            >
                              {selected && (
                                <motion.span
                                  layoutId="travel-day-strip-pill"
                                  transition={
                                    prefersReduced
                                      ? { duration: 0 }
                                      : { type: 'spring', stiffness: 420, damping: 32 }
                                  }
                                  aria-hidden="true"
                                  className="absolute inset-0 rounded-2xl bg-espresso shadow-xs"
                                />
                              )}
                              <div className="relative z-10 flex w-full items-center justify-between gap-1.5">
                                <span className="text-xs font-semibold">Ngày {idx + 1}</span>
                                {dayWorn && (
                                  <span
                                    aria-label="Đã mặc"
                                    className={`flex h-4 w-4 items-center justify-center rounded-full ${
                                      selected
                                        ? 'bg-sage text-alabaster'
                                        : 'bg-sage-mist text-sage'
                                    }`}
                                  >
                                    <Check className="h-2.5 w-2.5" aria-hidden="true" />
                                  </span>
                                )}
                              </div>
                              <div className="relative z-10 flex w-full items-baseline justify-between gap-1.5 tabular-nums">
                                <span
                                  className={`text-[11px] ${
                                    selected ? 'text-alabaster/80' : 'text-umber'
                                  }`}
                                >
                                  {label.shortDate}
                                </span>
                                {dayItem.weather && (
                                  <span
                                    className={`text-[11px] font-medium ${
                                      selected ? 'text-alabaster' : 'text-ink'
                                    }`}
                                  >
                                    {formatTempRange(dayItem.weather)}
                                  </span>
                                )}
                              </div>
                            </button>
                          );
                        })}
                      </div>

                      {isDayExhausted && onResetDaySwap && (
                        <ExhaustedRotationBanner
                          busy={isSwapping}
                          onReset={onResetDaySwap}
                        />
                      )}

                      {currentDay && (
                        <PlannerMagazinePage
                          day={currentDay}
                          dayIndex={selectedDayIndex}
                          totalDays={plan.days.length}
                          flipDirection={flipDirection}
                          flipVersion={flipVersion}
                          wardrobeItems={wardrobeItems}
                          itemsById={itemsById}
                          isLiked={isOutfitLiked(memory, currentDay.look.itemIds)}
                          isDraft={false}
                          isSwapping={isSwapping}
                          isMutating={isMutating}
                          onSwapDay={onSwapDay}
                          onMarkWorn={onMarkWorn}
                          onToggleLike={onToggleLike}
                          onSendToTryOn={onSendToTryOn}
                          onReplaceGarment={onReplaceGarment}
                          onAddGarment={onAddGarment}
                          onRemoveGarment={onRemoveGarment}
                          onCommitInlineEdits={onCommitInlineEdits}
                          onCancelInlineEdits={onCancelInlineEdits}
                          onAskFriendsThisLook={onAskFriendsThisLook}
                          isOpeningRoom={isOpeningRoom}
                          occasionLabelOverride={travelOccasionLabel(currentDay.occasion)}
                          onPrevDay={() => onSelectDay(Math.max(0, selectedDayIndex - 1))}
                          onNextDay={() =>
                            onSelectDay(Math.min(plan.days.length - 1, selectedDayIndex + 1))
                          }
                        />
                      )}
                    </div>
                  )}

                  {activeTag === 'packing' && (
                    <div className="space-y-4">
                      <section className="rounded-3xl border border-sand bg-surface p-5">
                        <div className="flex items-start justify-between gap-3">
                          <div>
                            <p className="m-0 text-xs font-medium tracking-[0.14em] text-terra-ink uppercase">
                              Vali tối giản
                            </p>
                            <h3 className="mt-1 mb-0 font-serif text-2xl font-medium text-ink tabular-nums">
                              Gom gọn {packedIds.length} món
                            </h3>
                            <p className="mt-1 mb-0 text-xs text-umber tabular-nums">
                              Cho {stats.totalOutfitSlots} lượt phối ·{' '}
                              <strong className="text-sage">
                                Tiết kiệm {stats.savedItemCount} món
                              </strong>
                            </p>
                          </div>
                          <div className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-terra-wash text-terra-ink">
                            <Luggage className="h-5 w-5" aria-hidden="true" />
                          </div>
                        </div>

                        <div className="mt-4">
                          <div className="mb-1.5 flex items-center justify-between text-xs tabular-nums">
                            <span className="font-medium text-ink">Đã bỏ vào vali</span>
                            <span className="text-umber">
                              {checkedSet.size}/{packedIds.length} món ({packedProgressPct}%)
                            </span>
                          </div>
                          <div className="h-2 w-full overflow-hidden rounded-full bg-stone">
                            <div
                              className="h-full rounded-full bg-sage transition-all duration-300"
                              style={{ width: `${packedProgressPct}%` }}
                            />
                          </div>
                        </div>

                        {plan.packingTips.length > 0 && (
                          <ul className="mt-4 mb-0 list-disc space-y-1.5 rounded-2xl border border-sand/80 bg-alabaster py-3 pr-4 pl-7 text-xs leading-relaxed text-umber">
                            {plan.packingTips.map((tip) => (
                              <li key={tip}>{tip}</li>
                            ))}
                          </ul>
                        )}
                      </section>

                      {availableCategories.length > 2 && (
                        <div className="flex flex-wrap gap-1.5">
                          {availableCategories.map((cat) => {
                            const selected = categoryFilter === cat;
                            return (
                              <button
                                key={cat}
                                type="button"
                                onClick={() => setCategoryFilter(cat)}
                                className={`min-h-[36px] rounded-full border px-3 text-xs font-medium transition-colors active:scale-[0.97] cursor-pointer ${
                                  selected
                                    ? 'border-espresso bg-espresso text-alabaster'
                                    : 'border-sand bg-surface text-umber hover:bg-stone'
                                }`}
                              >
                                {categoryLabel(cat)}
                              </button>
                            );
                          })}
                        </div>
                      )}

                      <div className="space-y-2">
                        {filteredPackedIds.map((itemId) => {
                          const garment = itemsById.get(itemId);
                          if (!garment) return null;
                          const checked = checkedSet.has(itemId);
                          const wearDays = stats.wearDaysById.get(itemId) ?? 1;
                          const imgUrl = resolveGarmentImageUrl(garment);

                          return (
                            <motion.button
                              key={itemId}
                              type="button"
                              role="checkbox"
                              aria-checked={checked}
                              whileTap={prefersReduced ? undefined : { scale: 0.98 }}
                              onClick={() => onToggleCheckedItem(itemId)}
                              className={`flex min-h-[56px] w-full items-center gap-3 rounded-2xl border px-3 py-2 text-left transition-colors cursor-pointer ${
                                checked
                                  ? 'border-sage/35 bg-sage-mist/60'
                                  : 'border-sand bg-surface hover:bg-stone/60'
                              }`}
                            >
                              <span
                                className={`flex h-5 w-5 shrink-0 items-center justify-center rounded-md border transition-colors ${
                                  checked
                                    ? 'border-sage bg-sage text-alabaster'
                                    : 'border-umber/40 bg-surface'
                                }`}
                                aria-hidden="true"
                              >
                                {checked && <Check className="h-3.5 w-3.5" />}
                              </span>

                              <div className="h-11 w-11 shrink-0 overflow-hidden rounded-xl border border-sand bg-stone">
                                {imgUrl ? (
                                  <img
                                    src={imgUrl}
                                    alt=""
                                    className="h-full w-full object-cover"
                                  />
                                ) : (
                                  <div className="flex h-full w-full items-center justify-center text-umber">
                                    <Shirt className="h-4 w-4" aria-hidden="true" />
                                  </div>
                                )}
                              </div>

                              <div className="min-w-0 flex-1">
                                <p
                                  className={`m-0 truncate text-xs font-medium ${
                                    checked ? 'text-umber line-through' : 'text-ink'
                                  }`}
                                >
                                  {garment.name}
                                </p>
                                <p className="mt-0.5 mb-0 text-[11px] text-umber tabular-nums">
                                  {categoryLabel(garment.category)} · Mặc {wearDays} ngày
                                </p>
                              </div>
                            </motion.button>
                          );
                        })}
                      </div>
                    </div>
                  )}

                  {activeTag === 'room' && (
                    <div className="space-y-4">
                      <section className="rounded-3xl border border-sand bg-surface p-5">
                        <h3 className="m-0 font-serif text-xl font-medium text-ink">
                          Gửi tối đa 5 bộ sang Phòng thử đồ chung
                        </h3>
                        <p className="mt-1.5 mb-0 text-xs leading-relaxed text-umber">
                          Hệ thống sẽ tạo ngay một phòng chung dán sẵn các bộ đồ của chuyến đi{' '}
                          <strong>{plan.destination}</strong> và bật mã QR để bạn bè vào thả tim, góp ý theo thời gian thực.
                        </p>

                        <div className="mt-4 space-y-2.5">
                          {plan.days.slice(0, 5).map((dayItem, idx) => {
                            const label = formatVietnameseDayLabel(dayItem.date);
                            return (
                              <div
                                key={dayItem.date}
                                className="flex items-center justify-between gap-3 rounded-2xl border border-sand/80 bg-alabaster px-3.5 py-2.5"
                              >
                                <div className="min-w-0">
                                  <p className="m-0 text-xs font-semibold text-ink">
                                    Ngày {idx + 1} · {label.shortDate}
                                  </p>
                                  <p className="m-0 truncate text-[11px] text-umber">
                                    {dayItem.look.itemIds.length} món đồ
                                  </p>
                                </div>
                                <div className="flex shrink-0 -space-x-2">
                                  {dayItem.look.itemIds.slice(0, 4).map((id) => {
                                    const g = itemsById.get(id);
                                    const imgUrl = g ? resolveGarmentImageUrl(g) : null;
                                    return (
                                      <div
                                        key={id}
                                        className="h-9 w-9 overflow-hidden rounded-full border-2 border-surface bg-stone"
                                      >
                                        {imgUrl ? (
                                          <img
                                            src={imgUrl}
                                            alt=""
                                            className="h-full w-full object-cover"
                                          />
                                        ) : (
                                          <div className="flex h-full w-full items-center justify-center text-umber">
                                            <Shirt className="h-3.5 w-3.5" aria-hidden="true" />
                                          </div>
                                        )}
                                      </div>
                                    );
                                  })}
                                </div>
                              </div>
                            );
                          })}
                        </div>

                        <ShimmerCta
                          onClick={onOpenRoomWithTrip}
                          disabled={isOpeningRoom || plan.days.length === 0}
                          className="mt-5 w-full !min-h-[48px]"
                        >
                          {isOpeningRoom ? (
                            <>
                              <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                              <span>Đang mở phòng chung…</span>
                            </>
                          ) : (
                            <>
                              <Users className="h-4 w-4" aria-hidden="true" />
                              <span>Mở Phòng thử đồ &amp; Hiện mã QR</span>
                            </>
                          )}
                        </ShimmerCta>
                      </section>
                    </div>
                  )}
                </motion.div>
              </AnimatePresence>
            </div>
          </motion.aside>
        </div>
      )}
    </AnimatePresence>
  );
}
