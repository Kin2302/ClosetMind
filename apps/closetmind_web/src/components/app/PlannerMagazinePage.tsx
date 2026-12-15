import { useMemo, useState } from 'react';
import { motion, useReducedMotion } from 'motion/react';
import {
  BurstReactionButton,
  CollapsiblePanel,
  TiltSpotlightCard,
} from '../motion/AtelierMotion';
import {
  AlertCircle,
  Check,
  ChevronLeft,
  ChevronRight,
  Cloud,
  CloudRain,
  CloudSun,
  Heart,
  Loader2,
  Plus,
  RefreshCw,
  RotateCcw,
  Shirt,
  Sparkles,
  Sun,
  Trash2,
  Users,
} from 'lucide-react';
import type { GarmentItem } from '../../data/sampleGarments';
import { resolveGarmentImageUrl } from '../../data/wardrobeRepo';
import { categoryLabel, occasionLabel } from '../../data/wardrobeCatalog';
import {
  ADD_CATEGORY_ORDER,
  canRemoveGarmentFromOutfit,
  formatTempRange,
  formatVietnameseDayLabel,
  formatWeatherExtras,
  MAX_OUTFIT_ITEMS,
  pruneDayAgainstWardrobe,
  sortOutfitGarments,
  type WeeklyDayPlan,
} from '../../data/plannerModels';

function WeatherGlyph({ conditionCode }: { conditionCode: string }) {
  const code = conditionCode.toLowerCase();
  if (code.includes('rain') || code.includes('drizzle') || code.includes('storm')) {
    return <CloudRain className="h-5 w-5 text-terra-ink" aria-hidden="true" />;
  }
  if (code.includes('partly') || code.includes('few')) {
    return <CloudSun className="h-5 w-5 text-terra-ink" aria-hidden="true" />;
  }
  if (code.includes('cloud') || code.includes('overcast') || code.includes('fog')) {
    return <Cloud className="h-5 w-5 text-umber" aria-hidden="true" />;
  }
  return <Sun className="h-5 w-5 text-terra-ink" aria-hidden="true" />;
}

function GarmentTileImage({ item }: { item: GarmentItem }) {
  const [imgError, setImgError] = useState(false);
  const url = resolveGarmentImageUrl(item);

  if (url && !imgError) {
    return (
      <img
        src={url}
        alt={item.name}
        onError={() => setImgError(true)}
        className="h-full w-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
      />
    );
  }
  return (
    <div className="flex h-full w-full items-center justify-center text-umber">
      <Shirt className="h-8 w-8" aria-hidden="true" />
    </div>
  );
}

export function PlannerMagazinePage({
  day,
  dayIndex,
  totalDays,
  flipDirection,
  flipVersion,
  wardrobeItems,
  itemsById,
  isLiked,
  isDraft,
  isSwapping,
  isMutating,
  onSwapDay,
  onMarkWorn,
  onToggleLike,
  onSendToTryOn,
  onReplaceGarment,
  onAddGarment,
  onRemoveGarment,
  onCommitInlineEdits,
  onCancelInlineEdits,
  onAskFriendsThisLook,
  isOpeningRoom = false,
  occasionLabelOverride,
  onPrevDay,
  onNextDay,
}: {
  day: WeeklyDayPlan;
  dayIndex: number;
  totalDays: number;
  flipDirection: 1 | -1;
  flipVersion: number;
  wardrobeItems: readonly GarmentItem[];
  itemsById: ReadonlyMap<string, GarmentItem>;
  isLiked: boolean;
  isDraft: boolean;
  isSwapping: boolean;
  isMutating: boolean;
  onSwapDay: () => void;
  onMarkWorn: () => void;
  onToggleLike: () => void;
  onSendToTryOn: () => void;
  onReplaceGarment: (oldId: string, newId: string) => void;
  onAddGarment: (garmentId: string) => void;
  onRemoveGarment: (garmentId: string) => void;
  onCommitInlineEdits: () => void;
  onCancelInlineEdits: () => void;
  onAskFriendsThisLook?: () => void;
  isOpeningRoom?: boolean;
  occasionLabelOverride?: string;
  onPrevDay?: () => void;
  onNextDay?: () => void;
}) {
  const prefersReduced = useReducedMotion();
  const [editingGarmentId, setEditingGarmentId] = useState<string | null>(null);
  const [addingCategory, setAddingCategory] = useState<string | null>(null);
  const [hasPendingInlineEdits, setHasPendingInlineEdits] = useState(false);

  const dayMeta = formatVietnameseDayLabel(day.date);
  const validIds = useMemo(() => new Set(itemsById.keys()), [itemsById]);
  const pruneState = useMemo(
    () => pruneDayAgainstWardrobe(day, validIds),
    [day, validIds],
  );
  const garments = useMemo(
    () => sortOutfitGarments(day.look.itemIds, itemsById),
    [day.look.itemIds, itemsById],
  );

  const dayIdSet = useMemo(() => new Set(day.look.itemIds), [day.look.itemIds]);

  const swapTarget = editingGarmentId ? itemsById.get(editingGarmentId) ?? null : null;
  const swapCandidates = useMemo(() => {
    if (!swapTarget) return [];
    return wardrobeItems.filter(
      (g) => g.category === swapTarget.category && g.id !== swapTarget.id && !dayIdSet.has(g.id),
    );
  }, [wardrobeItems, swapTarget, dayIdSet]);

  const addCandidates = useMemo(() => {
    if (!addingCategory) return [];
    return wardrobeItems.filter(
      (g) => g.category === addingCategory && !dayIdSet.has(g.id),
    );
  }, [wardrobeItems, addingCategory, dayIdSet]);

  const availableAddCategories = useMemo(
    () =>
      ADD_CATEGORY_ORDER.filter((cat) =>
        wardrobeItems.some((g) => g.category === cat && !dayIdSet.has(g.id)),
      ),
    [wardrobeItems, dayIdSet],
  );

  const canRemoveTarget =
    editingGarmentId != null &&
    canRemoveGarmentFromOutfit(day.look.itemIds, editingGarmentId, itemsById);

  const isWorn = Boolean(day.wornAt);
  const isBusy = isSwapping || isMutating;

  const handleOpenGarmentSwap = (garmentId: string) => {
    if (isBusy) return;
    setAddingCategory(null);
    setEditingGarmentId((prev) => (prev === garmentId ? null : garmentId));
  };

  const handleStartAdd = () => {
    if (isBusy || day.look.itemIds.length >= MAX_OUTFIT_ITEMS) return;
    setEditingGarmentId(null);
    const firstCat = availableAddCategories[0] ?? 'outerwear';
    setAddingCategory((prev) => (prev ? null : firstCat));
  };

  const handleSelectReplacement = (oldId: string, newId: string) => {
    onReplaceGarment(oldId, newId);
    setEditingGarmentId(newId);
    setHasPendingInlineEdits(true);
  };

  const handleSelectAddition = (newId: string) => {
    onAddGarment(newId);
    setAddingCategory(null);
    setEditingGarmentId(newId);
    setHasPendingInlineEdits(true);
  };

  const handleRemoveSelected = (targetId: string) => {
    onRemoveGarment(targetId);
    setEditingGarmentId(null);
    setHasPendingInlineEdits(true);
  };

  const handleDoneInline = () => {
    setEditingGarmentId(null);
    setAddingCategory(null);
    if (hasPendingInlineEdits) {
      setHasPendingInlineEdits(false);
      onCommitInlineEdits();
    }
  };

  const handleUndoInline = () => {
    setEditingGarmentId(null);
    setAddingCategory(null);
    setHasPendingInlineEdits(false);
    onCancelInlineEdits();
  };

  const pageKey = `${day.date}:${flipVersion}`;
  const pageNumber = String(dayIndex + 1).padStart(2, '0');
  const totalNumber = String(totalDays).padStart(2, '0');
  const hasPrevPage = Boolean(onPrevDay) && dayIndex > 0;
  const hasNextPage = Boolean(onNextDay) && dayIndex < totalDays - 1;

  return (
    <div className="relative pb-3">
      {/* Stacked linen paper edges underneath to give tactile open-book depth */}
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-x-3 bottom-1.5 top-2 rounded-3xl border border-sand/85 bg-[#F4EFE5] shadow-xs"
      />
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-x-1.5 bottom-2.5 top-1 rounded-3xl border border-sand/90 bg-[#F8F4EB]"
      />

      <article className="relative overflow-hidden rounded-3xl border border-sand bg-surface shadow-sm">
        {/* Soft center book-spine crease shadow on desktop 50/50 double-page spread */}
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-y-0 left-1/2 z-10 hidden w-8 -translate-x-1/2 lg:block"
          style={{
            background:
              'linear-gradient(90deg, rgba(38,32,27,0) 0%, rgba(38,32,27,0.07) 48%, rgba(255,252,247,0.4) 52%, rgba(38,32,27,0) 100%)',
          }}
        />

        <div className="relative grid grid-cols-1 lg:grid-cols-2">
          {/* Left Spread: Outfit Collage + Inline Tap-to-Swap */}
          <div className="border-b border-sand bg-alabaster/60 p-5 sm:p-7 lg:border-b-0 lg:border-r">
            <div className="mb-4 flex flex-wrap items-center justify-between gap-2">
              <p className="m-0 text-xs font-medium tracking-[0.14em] text-umber uppercase">
                Bộ phối trong ngày · {garments.length} món
              </p>
              {day.look.itemIds.length < MAX_OUTFIT_ITEMS &&
                availableAddCategories.length > 0 && (
                  <button
                    type="button"
                    onClick={handleStartAdd}
                    disabled={isBusy}
                    className="inline-flex min-h-[44px] items-center gap-1.5 rounded-full border border-sand bg-surface px-3.5 text-xs font-medium text-ink transition-colors hover:bg-stone cursor-pointer disabled:opacity-55"
                  >
                    <Plus className="h-3.5 w-3.5" aria-hidden="true" />
                    Thêm món vào bộ
                  </button>
                )}
            </div>

            {pruneState.missingCount > 0 && (
              <div
                role="alert"
                className="mb-4 flex items-start gap-2.5 rounded-2xl border border-terra/30 bg-terra-wash px-4 py-3 text-sm text-terra-ink"
              >
                <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" aria-hidden="true" />
                <p className="m-0">
                  Có {pruneState.missingCount} món trong bộ này đã bị xóa khỏi tủ. Hãy bấm{' '}
                  <strong>Đổi riêng ngày này</strong> hoặc <strong>Tạo lịch mới</strong>.
                </p>
              </div>
            )}

            {/* Collage Grid with gentle in-place morph */}
            <motion.div
              key={pageKey}
              initial={
                prefersReduced
                  ? false
                  : { opacity: 0, scale: 0.985, x: flipDirection > 0 ? 10 : -10 }
              }
              animate={{ opacity: 1, scale: 1, x: 0 }}
              transition={{ duration: 0.26, ease: [0.22, 1, 0.36, 1] }}
              className={`grid gap-3 sm:gap-4 ${
                garments.length <= 2 ? 'grid-cols-2' : 'grid-cols-2 sm:grid-cols-3'
              }`}
            >
              {garments.map((item, idx) => {
                const isEditingThis = editingGarmentId === item.id;
                const featureTall = garments.length === 3 && idx === 0;
                return (
                  <motion.div
                    key={item.id}
                    initial={prefersReduced ? false : { opacity: 0, y: 6, scale: 0.97 }}
                    animate={{ opacity: 1, y: 0, scale: 1 }}
                    transition={{
                      duration: 0.24,
                      delay: prefersReduced ? 0 : idx * 0.04,
                      ease: [0.22, 1, 0.36, 1],
                    }}
                    className={featureTall ? 'col-span-2 sm:col-span-1' : ''}
                  >
                    <TiltSpotlightCard className="h-full rounded-2xl">
                      <button
                        type="button"
                        onClick={() => handleOpenGarmentSwap(item.id)}
                        aria-label={`Đổi món ${item.name}`}
                        aria-pressed={isEditingThis}
                        className={`group relative flex h-full w-full flex-col overflow-hidden rounded-2xl border text-left transition-all cursor-pointer min-h-[44px] ${
                          isEditingThis
                            ? 'border-terra ring-2 ring-terra/35 bg-terra-wash/30'
                            : 'border-sand bg-surface hover:border-terra/50 hover:shadow-sm'
                        }`}
                      >
                        <div className="relative aspect-[3/4] w-full overflow-hidden bg-stone">
                          <GarmentTileImage item={item} />
                          <span
                            className={`absolute right-2.5 top-2.5 rounded-full px-2.5 py-1 text-[11px] font-medium backdrop-blur-xs transition-colors ${
                              isEditingThis
                                ? 'bg-espresso text-alabaster'
                                : 'border border-sand bg-surface/90 text-ink'
                            }`}
                          >
                            {isEditingThis ? 'Đang chọn' : 'Đổi món'}
                          </span>
                        </div>
                        <div className="flex flex-1 flex-col justify-between gap-0.5 p-3">
                          <p className="m-0 line-clamp-2 text-sm font-medium text-ink">
                            {item.name}
                          </p>
                          <p className="m-0 text-xs text-umber">
                            {categoryLabel(item.category)}
                          </p>
                        </div>
                      </button>
                    </TiltSpotlightCard>
                  </motion.div>
                );
              })}
            </motion.div>

              <p className="mt-3 mb-0 text-xs text-umber">
                Chạm vào món bất kỳ trên trang để tự tay đổi món khác từ tủ đồ.
              </p>

              {/* Inline Tap-to-Swap / Add Tray */}
              <CollapsiblePanel open={Boolean(editingGarmentId || addingCategory)}>
                <div
                  aria-label="Khay tự chỉnh món đồ"
                  className="mt-4 rounded-2xl border border-sand bg-surface p-4 shadow-xs"
                >
                  <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
                    <p className="m-0 text-sm font-medium text-ink">
                      {swapTarget
                        ? `Đổi "${swapTarget.name}" (${categoryLabel(swapTarget.category)})`
                        : `Thêm món vào bộ (${day.look.itemIds.length}/${MAX_OUTFIT_ITEMS})`}
                    </p>
                    <div className="flex items-center gap-2">
                      {hasPendingInlineEdits && (
                        <button
                          type="button"
                          onClick={handleUndoInline}
                          className="inline-flex min-h-[44px] items-center gap-1 rounded-full border border-sand bg-alabaster px-3 text-xs font-medium text-umber hover:text-ink cursor-pointer"
                        >
                          <RotateCcw className="h-3.5 w-3.5" aria-hidden="true" />
                          Hoàn tác
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={handleDoneInline}
                        className="inline-flex min-h-[44px] items-center gap-1 rounded-full bg-espresso px-4 text-xs font-medium text-alabaster hover:bg-[#2c2825] cursor-pointer"
                      >
                        <Check className="h-3.5 w-3.5" aria-hidden="true" />
                        Xong
                      </button>
                    </div>
                  </div>

                  {addingCategory && (
                    <div className="mb-3 flex flex-wrap gap-1.5">
                      {availableAddCategories.map((cat) => (
                        <button
                          key={cat}
                          type="button"
                          onClick={() => setAddingCategory(cat)}
                          className={`min-h-[44px] rounded-full border px-3.5 text-xs font-medium cursor-pointer transition-colors ${
                            addingCategory === cat
                              ? 'border-espresso bg-espresso text-alabaster'
                              : 'border-sand bg-alabaster text-umber hover:text-ink'
                          }`}
                        >
                          {categoryLabel(cat)}
                        </button>
                      ))}
                    </div>
                  )}

                  {swapTarget && (
                    <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
                      <span className="text-xs text-umber">
                        {swapCandidates.length > 0
                          ? `Chọn 1 trong ${swapCandidates.length} món cùng nhóm bên dưới:`
                          : 'Chưa có món khác cùng nhóm trong tủ đồ.'}
                      </span>
                      <button
                        type="button"
                        disabled={!canRemoveTarget}
                        onClick={() => handleRemoveSelected(swapTarget.id)}
                        title={
                          canRemoveTarget
                            ? 'Bỏ món này khỏi bộ'
                            : 'Bộ cần giữ tối thiểu Áo + Quần/Chân váy hoặc Váy liền'
                        }
                        className="inline-flex min-h-[44px] items-center gap-1.5 rounded-full border border-sand px-3 text-xs font-medium text-danger hover:bg-danger-bg cursor-pointer disabled:opacity-45 disabled:cursor-not-allowed"
                      >
                        <Trash2 className="h-3.5 w-3.5" aria-hidden="true" />
                        Bỏ khỏi bộ
                      </button>
                    </div>
                  )}

                  <div className="flex gap-2.5 overflow-x-auto pb-1 no-scrollbar">
                    {(swapTarget ? swapCandidates : addCandidates).map((candidate) => (
                      <button
                        key={candidate.id}
                        type="button"
                        onClick={() =>
                          swapTarget
                            ? handleSelectReplacement(swapTarget.id, candidate.id)
                            : handleSelectAddition(candidate.id)
                        }
                        className="group flex w-28 shrink-0 flex-col overflow-hidden rounded-xl border border-sand bg-alabaster text-left transition-colors hover:border-terra cursor-pointer"
                      >
                        <div className="aspect-[3/4] w-full overflow-hidden bg-stone">
                          <GarmentTileImage item={candidate} />
                        </div>
                        <span className="line-clamp-2 p-2 text-xs font-medium text-ink">
                          {candidate.name}
                        </span>
                      </button>
                    ))}
                  </div>
                </div>
              </CollapsiblePanel>
            </div>

            {/* Right Spread: Editorial Day Info, Weather, Stylist Note & Actions */}
            <div className="flex flex-col justify-between gap-6 p-6 sm:p-8">
              <motion.div
                key={pageKey}
                initial={prefersReduced ? false : { opacity: 0, y: 6, scale: 0.99 }}
                animate={{ opacity: 1, y: 0, scale: 1 }}
                transition={{ duration: 0.26, ease: [0.22, 1, 0.36, 1] }}
                className="space-y-5"
              >
                {/* Issue & Day Header */}
                <div className="flex flex-wrap items-start justify-between gap-3">
                  <div>
                    <p className="m-0 text-xs font-medium tracking-[0.16em] text-terra-ink uppercase tabular-nums">
                      Trang {pageNumber} / {totalNumber}
                    </p>
                    <h2 className="mt-1 mb-0 font-serif text-2xl font-medium text-ink sm:text-[28px]">
                      {dayMeta.fullWeekday}, {dayMeta.shortDate}
                    </h2>
                  </div>

                  <span className="rounded-full border border-sand bg-stone px-3.5 py-1.5 text-xs font-medium text-ink">
                    {occasionLabelOverride ?? occasionLabel(day.occasion)}
                  </span>
                </div>

                {/* Weather Strip */}
                {day.weather && (
                  <div className="flex items-center justify-between gap-3 rounded-2xl border border-sand/80 bg-stone/65 px-4 py-3.5">
                    <div className="flex items-center gap-3">
                      <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-surface">
                        <WeatherGlyph conditionCode={day.weather.conditionCode} />
                      </div>
                      <div>
                        <p className="m-0 text-sm font-medium text-ink">
                          {day.weather.conditionVi || 'Thời tiết trong ngày'}
                        </p>
                        {day.weather.precipitationProbability != null && (
                          <p className="m-0 text-xs text-umber tabular-nums">
                            Khả năng mưa {day.weather.precipitationProbability}%
                          </p>
                        )}
                        {(() => {
                          const extras = formatWeatherExtras(day.weather);
                          return extras ? (
                            <p className="m-0 text-xs text-umber tabular-nums">
                              {extras}
                            </p>
                          ) : null;
                        })()}
                      </div>
                    </div>
                    <p className="m-0 font-serif text-xl font-medium text-ink tabular-nums">
                      {formatTempRange(day.weather)}
                    </p>
                  </div>
                )}

                {/* Stylist Explanation or Manual Edit Notice */}
                {day.isManuallyEdited ? (
                  <div className="rounded-2xl border border-sand bg-stone/60 p-4">
                    <p className="m-0 text-xs font-medium tracking-[0.12em] text-umber uppercase">
                      Bộ phối do bạn tự chỉnh
                    </p>
                    <p className="mt-1.5 mb-0 text-sm leading-relaxed text-umber">
                      Bạn đã tự thay đổi món trong ngày này nên lời giải thích từ Stylist AI trước đó đã được ẩn để tránh lệch thông tin.
                    </p>
                  </div>
                ) : (
                  <div className="rounded-2xl border border-terra/20 bg-terra-wash/65 p-4 sm:p-5">
                    <div className="mb-2 flex items-center gap-1.5 text-xs font-medium tracking-[0.12em] text-terra-ink uppercase">
                      <Sparkles className="h-3.5 w-3.5" aria-hidden="true" />
                      <span>Ghi chú từ Stylist AI</span>
                    </div>
                    <p className="m-0 max-w-prose text-[15px] leading-relaxed text-ink">
                      {day.look.explanation ||
                        'Bộ đồ được phối cân bằng màu sắc và phù hợp với thời tiết trong ngày.'}
                    </p>
                    {day.look.styleBadges.length > 0 && (
                      <div className="mt-3 flex flex-wrap gap-1.5">
                        {day.look.styleBadges.map((badge) => (
                          <span
                            key={badge}
                            className="rounded-full border border-terra/25 bg-surface px-3 py-1 text-xs font-medium text-terra-ink"
                          >
                            {badge}
                          </span>
                        ))}
                      </div>
                    )}
                  </div>
                )}

                {day.hasAdjacentRepeat && (
                  <p className="m-0 flex items-center gap-2 text-xs text-umber">
                    <AlertCircle className="h-3.5 w-3.5 shrink-0 text-terra-ink" aria-hidden="true" />
                    <span>
                      Có món chính giống ngày liền kề vì tủ đồ hiện còn ít lựa chọn cùng nhóm.
                    </span>
                  </p>
                )}

                {day.note && (
                  <p className="m-0 text-xs text-umber">
                    Ghi chú ngày này: <span className="text-ink">{day.note}</span>
                  </p>
                )}
              </motion.div>

              {/* Action Hierarchy: 1 Primary CTA + Secondary Row */}
              <div className="space-y-3 border-t border-sand pt-5">
                {isWorn ? (
                  <div className="flex min-h-[48px] w-full items-center justify-center gap-2 rounded-full border border-sage/30 bg-sage-mist px-5 text-sm font-medium text-sage">
                    <Check className="h-4 w-4" aria-hidden="true" />
                    <span>Đã mặc</span>
                  </div>
                ) : (
                  <button
                    type="button"
                    onClick={onMarkWorn}
                    disabled={isBusy || isDraft || !pruneState.valid}
                    className="btn-primary w-full !min-h-[48px]"
                  >
                    {isMutating ? (
                      <>
                        <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                        <span>Đang ghi nhận…</span>
                      </>
                    ) : (
                      <>
                        <Check className="h-4 w-4" aria-hidden="true" />
                        <span>Đã mặc hôm nay</span>
                      </>
                    )}
                  </button>
                )}

                {isDraft && !isWorn && (
                  <p className="m-0 text-center text-xs text-umber">
                    Bấm <strong>Lưu thay thế lịch cũ</strong> ở phía trên trước khi đánh dấu đã mặc.
                  </p>
                )}

                <div className="flex flex-wrap items-center gap-2">
                  <button
                    type="button"
                    onClick={onSwapDay}
                    disabled={isBusy}
                    className="btn-secondary flex-1 !px-4"
                  >
                    {isSwapping ? (
                      <>
                        <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                        <span>Đang phối bộ khác…</span>
                      </>
                    ) : (
                      <>
                        <RefreshCw className="h-4 w-4" aria-hidden="true" />
                        <span>Đổi riêng ngày này</span>
                      </>
                    )}
                  </button>

                  <button
                    type="button"
                    onClick={onSendToTryOn}
                    disabled={isBusy || garments.length === 0}
                    className="btn-secondary flex-1 !px-4"
                  >
                    <Sparkles className="h-4 w-4" aria-hidden="true" />
                    <span>Đem đi thử đồ AI</span>
                  </button>

                  <BurstReactionButton
                    active={isLiked}
                    onClick={onToggleLike}
                    disabled={isBusy || !pruneState.valid}
                    ariaLabel={isLiked ? 'Bỏ lưu bộ yêu thích' : 'Thả tim lưu gu bộ này'}
                    ariaPressed={isLiked}
                    className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-full border transition-colors disabled:opacity-55 ${
                      isLiked
                        ? 'border-terra/40 bg-terra-wash text-terra-ink'
                        : 'border-sand bg-surface text-umber hover:text-ink'
                    }`}
                  >
                    <Heart
                      className={`h-4 w-4 ${isLiked ? 'fill-current' : ''}`}
                      aria-hidden="true"
                    />
                  </BurstReactionButton>
                </div>

                {onAskFriendsThisLook && (
                  <button
                    type="button"
                    onClick={onAskFriendsThisLook}
                    disabled={isBusy || isOpeningRoom || garments.length === 0}
                    className="btn-secondary w-full !min-h-[44px] !px-4 text-xs"
                  >
                    {isOpeningRoom ? (
                      <>
                        <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                        <span>Đang mở phòng chung…</span>
                      </>
                    ) : (
                      <>
                        <Users className="h-4 w-4" aria-hidden="true" />
                        <span>Hỏi riêng bộ này trong Phòng chung</span>
                      </>
                    )}
                  </button>
                )}
              </div>
            </div>

        </div>

        {/* Lookbook Bottom Footer + Tactile Curled Page-Turn Corners */}
        {(onPrevDay || onNextDay) && (
          <div className="relative flex items-center justify-between border-t border-sand/80 bg-[#FAF7F0]/90 px-3 py-2 sm:px-5">
            {/* Bottom-left curled corner: Previous Day */}
            <div className="flex min-w-[116px] justify-start">
              {hasPrevPage ? (
                <button
                  type="button"
                  onClick={onPrevDay}
                  aria-label="Lật về ngày trước"
                  className="group relative inline-flex min-h-[44px] items-center gap-1.5 rounded-xl px-3 text-xs font-medium text-umber transition-all hover:-translate-y-0.5 hover:bg-stone/70 hover:text-ink cursor-pointer"
                >
                  <ChevronLeft
                    className="h-4 w-4 transition-transform group-hover:-translate-x-0.5"
                    aria-hidden="true"
                  />
                  <span>Trang trước</span>
                </button>
              ) : (
                <span className="px-3 text-xs text-umber/45">Trang đầu</span>
              )}
            </div>

            {/* Center editorial page indicator */}
            <div className="flex items-center gap-2 text-xs text-umber tabular-nums">
              <span className="font-medium tracking-[0.12em] uppercase">
                Trang {String(dayIndex + 1).padStart(2, '0')} / {totalNumber}
              </span>
            </div>

            {/* Bottom-right curled corner: Next Day */}
            <div className="flex min-w-[116px] justify-end">
              {hasNextPage ? (
                <button
                  type="button"
                  onClick={onNextDay}
                  aria-label="Lật sang ngày tiếp theo"
                  className="group relative inline-flex min-h-[44px] items-center gap-1.5 overflow-hidden rounded-xl border border-sand/90 bg-surface pl-3.5 pr-4 text-xs font-medium text-ink shadow-xs transition-all hover:-translate-y-0.5 hover:border-terra/50 hover:shadow-sm cursor-pointer"
                >
                  <span>Lật trang sau</span>
                  <ChevronRight
                    className="h-4 w-4 transition-transform group-hover:translate-x-0.5"
                    aria-hidden="true"
                  />
                  {/* Tactile folded page-corner triangle */}
                  <span
                    aria-hidden="true"
                    className="pointer-events-none absolute bottom-0 right-0 h-3 w-3 transition-all duration-200 group-hover:h-4 group-hover:w-4"
                    style={{
                      background:
                        'linear-gradient(135deg, #EAE2D3 0%, #DFD4C0 48%, #FAF7F2 52%)',
                      boxShadow: '-1px -1px 2px rgba(38,32,27,0.08)',
                    }}
                  />
                </button>
              ) : (
                <span className="px-3 text-xs text-umber/45">Trang cuối</span>
              )}
            </div>
          </div>
        )}
      </article>
    </div>
  );
}
