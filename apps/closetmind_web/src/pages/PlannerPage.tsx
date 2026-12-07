import { useEffect, useMemo, useRef, useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import {
  AlertCircle,
  CalendarDays,
  Check,
  Loader2,
  Shirt,
  SlidersHorizontal,
  Sparkles,
  X,
} from 'lucide-react';
import { useAuth } from '../auth/AuthContext';
import {
  buildSampleGarments,
  type GarmentItem,
  type SampleWardrobePack,
} from '../data/sampleGarments';
import { seedSampleGarments, watchGarments } from '../data/wardrobeRepo';
import {
  canMakeOutfit,
  cityLabel,
  createDefaultStyleMemory,
  findInitialDayIndex,
  formatTempRange,
  formatVietnameseDayLabel,
  isOutfitLiked,
  MAX_AVOIDED_ITEMS,
  MAX_LIKED_OUTFITS,
  MAX_PREFERRED_COLORS,
  MAX_SKIPPED_OUTFITS,
  presetLabel,
  sameIdSet,
  sanitizeStyleMemory,
  type PlannerOccasion,
  type StyleMemory,
  type StylePresetKey,
  type WeeklyDayPlan,
  type WeeklyPlan,
} from '../data/plannerModels';
import {
  commitWeeklyDayWorn,
  loadStyleMemory,
  loadWeeklyPlan,
  saveStyleMemory,
  saveWeeklyPlan,
} from '../data/plannerRepo';
import {
  buildPreviewSwapOutfit,
  buildPreviewWeeklyPlan,
  generateWeeklyPlan,
  swapWeeklyDay,
} from '../lib/plannerService';
import { ApiClientError } from '../lib/apiClient';
import { writeTryOnHandoffIds } from '../data/tryOnModels';
import { PlannerConfigDrawer } from '../components/app/PlannerConfigDrawer';
import { PlannerMagazinePage } from '../components/app/PlannerMagazinePage';

export interface PlannerPagePreviewProps {
  initialItems: GarmentItem[];
  initialPlan?: WeeklyPlan | null;
  initialMemory?: StyleMemory;
  greetingNameOverride?: string;
}

export function PlannerPage({ preview }: { preview?: PlannerPagePreviewProps } = {}) {
  const { user } = useAuth();
  const navigate = useNavigate();
  const prefersReduced = useReducedMotion();
  const isPreview = Boolean(preview);

  const [items, setItems] = useState<GarmentItem[]>(() => preview?.initialItems ?? []);
  const [memory, setMemory] = useState<StyleMemory>(
    () => preview?.initialMemory ?? createDefaultStyleMemory(),
  );
  const [savedPlan, setSavedPlan] = useState<WeeklyPlan | null>(
    () => preview?.initialPlan ?? null,
  );
  const [draftPlan, setDraftPlan] = useState<WeeklyPlan | null>(null);
  const [selectedDayIndex, setSelectedDayIndex] = useState<number>(() =>
    findInitialDayIndex(preview?.initialPlan ?? null),
  );
  const [flipDirection, setFlipDirection] = useState<1 | -1>(1);
  const [flipVersion, setFlipVersion] = useState(0);

  const [dayCount, setDayCount] = useState<number>(7);
  const [occasion, setOccasion] = useState<PlannerOccasion>('work');
  const [note, setNote] = useState<string>('');

  const [loading, setLoading] = useState(!isPreview);
  const [isGenerating, setIsGenerating] = useState(false);
  const [isSavingDraft, setIsSavingDraft] = useState(false);
  const [isSwapping, setIsSwapping] = useState(false);
  const [isMutating, setIsMutating] = useState(false);
  const [seedingSample, setSeedingSample] = useState(false);
  const [configOpen, setConfigOpen] = useState(false);

  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [noticeMessage, setNoticeMessage] = useState<string | null>(null);
  const [statusToast, setStatusToast] = useState<string | null>(null);

  const preEditSnapshotRef = useRef<{ index: number; day: WeeklyDayPlan } | null>(null);
  const toastTimerRef = useRef<number | null>(null);

  const showToast = (msg: string) => {
    setStatusToast(msg);
    if (toastTimerRef.current != null) {
      window.clearTimeout(toastTimerRef.current);
    }
    toastTimerRef.current = window.setTimeout(() => {
      setStatusToast(null);
      toastTimerRef.current = null;
    }, 3200);
  };

  useEffect(() => {
    return () => {
      if (toastTimerRef.current != null) {
        window.clearTimeout(toastTimerRef.current);
      }
    };
  }, []);

  // Load garments + planner state in live mode
  useEffect(() => {
    if (isPreview || !user) return;
    let active = true;
    setLoading(true);
    setErrorMessage(null);

    const unsubscribe = watchGarments(
      user.uid,
      (nextItems) => {
        if (!active) return;
        setItems(nextItems);
      },
      (err) => {
        if (!active) return;
        setErrorMessage(err.message || 'Không thể tải danh sách tủ đồ.');
      },
    );

    void Promise.all([loadStyleMemory(user.uid), loadWeeklyPlan(user.uid)])
      .then(([loadedMemory, loadedPlan]) => {
        if (!active) return;
        setMemory(loadedMemory);
        setSavedPlan(loadedPlan);
        setDraftPlan(null);
        setSelectedDayIndex(findInitialDayIndex(loadedPlan));
      })
      .catch(() => {
        if (!active) return;
        setErrorMessage('Không thể tải lịch tuần đã lưu. Vui lòng kiểm tra kết nối mạng.');
      })
      .finally(() => {
        if (active) setLoading(false);
      });

    return () => {
      active = false;
      unsubscribe();
    };
  }, [isPreview, user]);

  const activePlan = draftPlan ?? savedPlan;
  const hasUnsavedDraft = draftPlan !== null;

  const itemsById = useMemo(
    () => new Map(items.map((item) => [item.id, item])),
    [items],
  );
  const validItemIds = useMemo(() => new Set(itemsById.keys()), [itemsById]);
  const wardrobeReady = useMemo(() => canMakeOutfit(items), [items]);

  const currentDay =
    activePlan && selectedDayIndex >= 0 && selectedDayIndex < activePlan.days.length
      ? activePlan.days[selectedDayIndex]
      : null;

  const persistMemory = async (nextMemory: StyleMemory) => {
    const clean = sanitizeStyleMemory(nextMemory, validItemIds);
    setMemory(clean);
    if (isPreview || !user) return;
    try {
      await saveStyleMemory(user.uid, clean);
    } catch {
      setErrorMessage('Chưa lưu được Gu thời trang lên đám mây. Vui lòng thử lại.');
    }
  };

  const handleSelectDay = (nextIdx: number) => {
    if (!activePlan || nextIdx < 0 || nextIdx >= activePlan.days.length) return;
    if (nextIdx === selectedDayIndex) return;
    preEditSnapshotRef.current = null;
    setFlipDirection(nextIdx > selectedDayIndex ? 1 : -1);
    setFlipVersion((v) => v + 1);
    setSelectedDayIndex(nextIdx);
  };

  const handleGenerateWeek = async () => {
    if (isGenerating || isSwapping || isMutating || !wardrobeReady) return;
    setIsGenerating(true);
    setErrorMessage(null);
    setNoticeMessage(null);
    preEditSnapshotRef.current = null;

    try {
      let nextPlan: WeeklyPlan;
      if (isPreview) {
        nextPlan = buildPreviewWeeklyPlan(items, { dayCount, occasion });
      } else {
        const res = await generateWeeklyPlan({
          items,
          dayCount,
          occasion,
          note,
          styleMemory: memory,
        });
        if (res.days.length === 0) {
          setErrorMessage('AI chưa phối được lịch lần này. Vui lòng thử lại.');
          return;
        }
        nextPlan = {
          days: res.days,
          notice: res.notice,
          createdAt: new Date().toISOString(),
        };
      }

      setConfigOpen(false);
      setFlipDirection(1);
      setFlipVersion((v) => v + 1);
      setSelectedDayIndex(0);

      if (savedPlan === null) {
        if (!isPreview && user) {
          await saveWeeklyPlan(user.uid, nextPlan);
        }
        setSavedPlan(nextPlan);
        setDraftPlan(null);
        showToast('Đã tạo và lưu lịch phối tuần.');
      } else {
        setDraftPlan(nextPlan);
        setNoticeMessage(nextPlan.notice);
      }
    } catch (err) {
      setErrorMessage(
        err instanceof ApiClientError
          ? err.message
          : 'Không thể tạo lịch phối tuần lúc này. Vui lòng thử lại.',
      );
    } finally {
      setIsGenerating(false);
    }
  };

  const handleConfirmDraft = async () => {
    if (!draftPlan || isSavingDraft) return;
    setIsSavingDraft(true);
    setErrorMessage(null);
    try {
      if (!isPreview && user) {
        await saveWeeklyPlan(user.uid, draftPlan);
      }
      setSavedPlan(draftPlan);
      setDraftPlan(null);
      setNoticeMessage(null);
      showToast('Đã lưu lịch phối tuần mới.');
    } catch {
      setErrorMessage('Chưa lưu được lịch mới lên đám mây. Vui lòng thử lại.');
    } finally {
      setIsSavingDraft(false);
    }
  };

  const handleDiscardDraft = () => {
    if (!draftPlan || isSavingDraft) return;
    preEditSnapshotRef.current = null;
    setDraftPlan(null);
    setNoticeMessage(null);
    setSelectedDayIndex(findInitialDayIndex(savedPlan));
    setFlipDirection(-1);
    setFlipVersion((v) => v + 1);
    showToast('Đã giữ lại lịch tuần trước đó.');
  };

  const handleSwapDay = async () => {
    if (!activePlan || !currentDay || isSwapping || isGenerating || isMutating) return;
    setIsSwapping(true);
    setErrorMessage(null);
    setNoticeMessage(null);
    preEditSnapshotRef.current = null;

    try {
      let swapped: WeeklyDayPlan | null = null;
      let notice: string | null = null;

      if (isPreview) {
        swapped = buildPreviewSwapOutfit(currentDay, items);
      } else {
        const prevIds =
          selectedDayIndex > 0 ? activePlan.days[selectedDayIndex - 1].look.itemIds : null;
        const nextIds =
          selectedDayIndex < activePlan.days.length - 1
            ? activePlan.days[selectedDayIndex + 1].look.itemIds
            : null;
        const res = await swapWeeklyDay({
          items,
          targetDay: currentDay,
          styleMemory: memory,
          previousDayItemIds: prevIds,
          nextDayItemIds: nextIds,
        });
        swapped = res.day;
        notice = res.notice;
      }

      if (!swapped) {
        showToast(notice ?? 'Không còn bộ mới phù hợp cho ngày này.');
        return;
      }

      const nextSkipped = [...currentDay.skippedOutfits, currentDay.look.itemIds].slice(
        -MAX_SKIPPED_OUTFITS,
      );
      const nextDays = [...activePlan.days];
      nextDays[selectedDayIndex] = {
        ...currentDay,
        look: swapped.look,
        weather: swapped.weather ?? currentDay.weather,
        hasAdjacentRepeat: swapped.hasAdjacentRepeat,
        isManuallyEdited: false,
        skippedOutfits: nextSkipped,
        wornAt: null,
      };
      const updatedPlan: WeeklyPlan = { ...activePlan, days: nextDays };

      if (hasUnsavedDraft) {
        setDraftPlan(updatedPlan);
      } else {
        if (!isPreview && user) {
          await saveWeeklyPlan(user.uid, updatedPlan);
        }
        setSavedPlan(updatedPlan);
      }
      setFlipDirection(1);
      setFlipVersion((v) => v + 1);
      if (notice) setNoticeMessage(notice);
    } catch (err) {
      setErrorMessage(
        err instanceof ApiClientError
          ? err.message
          : 'Không thể đổi bộ cho ngày này lúc này. Vui lòng thử lại.',
      );
    } finally {
      setIsSwapping(false);
    }
  };

  const applyInlineDayEdit = (nextItemIds: string[]) => {
    if (!activePlan || !currentDay) return;
    if (!preEditSnapshotRef.current || preEditSnapshotRef.current.index !== selectedDayIndex) {
      preEditSnapshotRef.current = { index: selectedDayIndex, day: currentDay };
    }
    const nextDays = [...activePlan.days];
    nextDays[selectedDayIndex] = {
      ...currentDay,
      look: {
        itemIds: nextItemIds,
        explanation: '',
        styleBadges: [],
      },
      hasAdjacentRepeat: false,
      isManuallyEdited: true,
      wornAt: null,
    };
    const updated: WeeklyPlan = { ...activePlan, days: nextDays };
    if (hasUnsavedDraft) {
      setDraftPlan(updated);
    } else {
      setSavedPlan(updated);
    }
  };

  const handleReplaceGarment = (oldId: string, newId: string) => {
    if (!currentDay || oldId === newId) return;
    const nextIds = currentDay.look.itemIds.map((id) => (id === oldId ? newId : id));
    applyInlineDayEdit(nextIds);
  };

  const handleAddGarment = (garmentId: string) => {
    if (!currentDay || currentDay.look.itemIds.includes(garmentId)) return;
    applyInlineDayEdit([...currentDay.look.itemIds, garmentId]);
  };

  const handleRemoveGarment = (garmentId: string) => {
    if (!currentDay) return;
    applyInlineDayEdit(currentDay.look.itemIds.filter((id) => id !== garmentId));
  };

  const handleCommitInlineEdits = async () => {
    preEditSnapshotRef.current = null;
    if (hasUnsavedDraft || !savedPlan) return;
    if (!isPreview && user) {
      setIsMutating(true);
      try {
        await saveWeeklyPlan(user.uid, savedPlan);
        showToast('Đã lưu bộ phối đã chỉnh tay.');
      } catch {
        setErrorMessage('Chưa lưu được chỉnh sửa lên đám mây. Vui lòng thử lại.');
      } finally {
        setIsMutating(false);
      }
    } else {
      showToast('Đã lưu bộ phối đã chỉnh tay.');
    }
  };

  const handleCancelInlineEdits = () => {
    const snap = preEditSnapshotRef.current;
    preEditSnapshotRef.current = null;
    if (!snap || !activePlan) return;
    const nextDays = [...activePlan.days];
    if (snap.index >= 0 && snap.index < nextDays.length) {
      nextDays[snap.index] = snap.day;
      const restored = { ...activePlan, days: nextDays };
      if (hasUnsavedDraft) setDraftPlan(restored);
      else setSavedPlan(restored);
    }
  };

  const handleMarkWorn = async () => {
    if (!savedPlan || hasUnsavedDraft || !currentDay || currentDay.wornAt || isMutating) return;
    const wornIds = currentDay.look.itemIds.filter((id) => validItemIds.has(id));
    if (wornIds.length !== currentDay.look.itemIds.length || wornIds.length < 2) {
      setErrorMessage('Bộ này có món đã bị xóa khỏi tủ nên chưa thể ghi nhận.');
      return;
    }

    const nowIso = new Date().toISOString();
    const nextDays = [...savedPlan.days];
    nextDays[selectedDayIndex] = { ...currentDay, wornAt: nowIso };
    const nextPlan: WeeklyPlan = { ...savedPlan, days: nextDays };

    const nextLiked = [
      wornIds,
      ...memory.likedOutfits.filter((existing) => !sameIdSet(existing, wornIds)),
    ].slice(0, MAX_LIKED_OUTFITS);

    const nextMemory = sanitizeStyleMemory(
      {
        ...memory,
        likedOutfits: nextLiked,
        avoidedItemIds: memory.avoidedItemIds.filter((id) => !wornIds.includes(id)),
      },
      validItemIds,
    );

    setIsMutating(true);
    setErrorMessage(null);
    try {
      if (!isPreview && user) {
        await commitWeeklyDayWorn(user.uid, {
          garmentIds: wornIds,
          memory: nextMemory,
          plan: nextPlan,
        });
      }
      setSavedPlan(nextPlan);
      setMemory(nextMemory);
      setItems((prev) =>
        prev.map((g) =>
          wornIds.includes(g.id)
            ? { ...g, wearCount: g.wearCount + 1, lastWornAt: new Date() }
            : g,
        ),
      );
      showToast('Đã ghi nhận lượt mặc hôm nay.');
    } catch {
      setErrorMessage('Không thể ghi nhận lượt mặc lúc này. Vui lòng thử lại.');
    } finally {
      setIsMutating(false);
    }
  };

  const handleToggleLike = async () => {
    if (!currentDay) return;
    const ids = currentDay.look.itemIds.filter((id) => validItemIds.has(id));
    if (ids.length < 2) return;
    const liked = isOutfitLiked(memory, ids);
    const rest = memory.likedOutfits.filter((existing) => !sameIdSet(existing, ids));
    const nextLiked = liked ? rest : [ids, ...rest].slice(0, MAX_LIKED_OUTFITS);
    await persistMemory({ ...memory, likedOutfits: nextLiked });
    showToast(liked ? 'Đã bỏ khỏi bộ yêu thích.' : 'Đã lưu bộ này vào Gu thời trang.');
  };

  const handleSendToTryOn = () => {
    if (!currentDay || currentDay.look.itemIds.length === 0) return;
    writeTryOnHandoffIds(currentDay.look.itemIds);
    navigate(import.meta.env.DEV && isPreview ? '/dev/tryon-preview' : '/app/try-on');
  };

  const handleTogglePreferredColor = (color: string) => {
    const exists = memory.preferredColors.includes(color);
    if (!exists && memory.preferredColors.length >= MAX_PREFERRED_COLORS) {
      setErrorMessage(`Chỉ chọn tối đa ${MAX_PREFERRED_COLORS} màu ưu tiên.`);
      return;
    }
    const nextColors = exists
      ? memory.preferredColors.filter((c) => c !== color)
      : [...memory.preferredColors, color];
    void persistMemory({ ...memory, preferredColors: nextColors });
  };

  const handleToggleAvoidedItem = (itemId: string) => {
    const exists = memory.avoidedItemIds.includes(itemId);
    if (!exists && memory.avoidedItemIds.length >= MAX_AVOIDED_ITEMS) {
      setErrorMessage(`Chỉ tạm hạn chế tối đa ${MAX_AVOIDED_ITEMS} món.`);
      return;
    }
    const nextAvoided = exists
      ? memory.avoidedItemIds.filter((id) => id !== itemId)
      : [...memory.avoidedItemIds, itemId];
    void persistMemory({ ...memory, avoidedItemIds: nextAvoided });
  };

  const handleQuickSeedSamples = async (pack: SampleWardrobePack) => {
    if (seedingSample) return;
    if (isPreview) {
      setItems((prev) => [...prev.filter((g) => !g.isSample), ...buildSampleGarments(pack)]);
      showToast(pack === 'men' ? 'Đã nạp tủ mẫu Nam (18 món).' : 'Đã nạp tủ mẫu Nữ (20 món).');
      return;
    }
    if (!user) return;
    setSeedingSample(true);
    setErrorMessage(null);
    try {
      await seedSampleGarments(user.uid, pack);
      showToast(pack === 'men' ? 'Đã nạp tủ mẫu Nam (18 món).' : 'Đã nạp tủ mẫu Nữ (20 món).');
    } catch {
      setErrorMessage('Không thể nạp tủ đồ mẫu lúc này. Vui lòng thử lại.');
    } finally {
      setSeedingSample(false);
    }
  };

  return (
    <div className="mx-auto max-w-[1320px] px-5 py-7 sm:px-8 lg:px-10">
      {/* Chapter Header */}
      <div className="mb-6 flex flex-wrap items-end justify-between gap-4">
        <div>
          <p className="m-0 text-sm font-semibold tracking-[0.12em] text-terra-ink uppercase">
            Chương 02 · Lịch tuần
          </p>
          <h1 className="mt-1 mb-0 font-serif text-3xl font-medium text-ink sm:text-4xl">
            Lịch phối đồ trong tuần
          </h1>
          <p className="mt-1.5 mb-0 text-sm text-umber tabular-nums">
            {activePlan ? `${activePlan.days.length} ngày` : `${dayCount} ngày`} ·{' '}
            {cityLabel(memory.cityId)} · {presetLabel(memory.stylePreset)}
          </p>
        </div>

        <button
          type="button"
          onClick={() => setConfigOpen(true)}
          disabled={isGenerating}
          className={activePlan ? 'btn-secondary' : 'btn-primary'}
        >
          <SlidersHorizontal className="h-4 w-4" aria-hidden="true" />
          <span>Tùy chỉnh & Tạo lịch</span>
        </button>
      </div>

      {/* Error / Notice Banners */}
      {errorMessage && (
        <div
          role="alert"
          className="mb-5 flex items-center justify-between gap-3 rounded-2xl border border-danger/25 bg-danger-bg px-4 py-3 text-sm text-danger"
        >
          <div className="flex items-center gap-2.5">
            <AlertCircle className="h-4 w-4 shrink-0" aria-hidden="true" />
            <span>{errorMessage}</span>
          </div>
          <button
            type="button"
            onClick={() => setErrorMessage(null)}
            aria-label="Đóng thông báo lỗi"
            className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full hover:bg-surface/60 cursor-pointer"
          >
            <X className="h-4 w-4" aria-hidden="true" />
          </button>
        </div>
      )}

      {noticeMessage && !errorMessage && (
        <div className="mb-5 flex items-center justify-between gap-3 rounded-2xl border border-terra/25 bg-terra-wash px-4 py-3 text-sm text-terra-ink">
          <span>{noticeMessage}</span>
          <button
            type="button"
            onClick={() => setNoticeMessage(null)}
            aria-label="Đóng ghi chú"
            className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full hover:bg-surface/60 cursor-pointer"
          >
            <X className="h-4 w-4" aria-hidden="true" />
          </button>
        </div>
      )}

      {/* Replacement Draft Confirmation Bar */}
      {hasUnsavedDraft && (
        <div className="mb-5 flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-terra/35 bg-terra-wash/80 px-5 py-3.5">
          <div>
            <p className="m-0 text-sm font-medium text-ink">
              Đang xem lịch gợi ý mới
            </p>
            <p className="m-0 text-xs text-umber">
              Lật xem qua các ngày rồi bấm lưu nếu bạn ưng ý bộ lịch này.
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={handleDiscardDraft}
              disabled={isSavingDraft}
              className="btn-secondary !min-h-[44px] !px-4 text-xs"
            >
              Quay lại lịch cũ
            </button>
            <button
              type="button"
              onClick={handleConfirmDraft}
              disabled={isSavingDraft}
              className="btn-primary !min-h-[44px] !px-5 text-xs"
            >
              {isSavingDraft ? (
                <>
                  <Loader2 className="h-3.5 w-3.5 animate-spin" aria-hidden="true" />
                  <span>Đang lưu…</span>
                </>
              ) : (
                <>
                  <Check className="h-3.5 w-3.5" aria-hidden="true" />
                  <span>Lưu thay thế lịch cũ</span>
                </>
              )}
            </button>
          </div>
        </div>
      )}

      {/* Main Content States */}
      {loading ? (
        <div className="space-y-4" aria-busy="true" aria-label="Đang tải lịch tuần">
          <div className="grid grid-cols-3 gap-2 sm:grid-cols-7">
            {Array.from({ length: 7 }).map((_, i) => (
              <div key={i} className="h-16 animate-pulse rounded-2xl bg-stone" />
            ))}
          </div>
          <div className="h-[460px] animate-pulse rounded-3xl bg-stone" />
        </div>
      ) : isGenerating ? (
        <div className="flex min-h-[380px] flex-col items-center justify-center rounded-3xl border border-sand bg-surface p-8 text-center">
          <Loader2 className="h-8 w-8 animate-spin text-terra-ink" aria-hidden="true" />
          <h2 className="mt-4 mb-1 font-serif text-2xl font-medium text-ink">
            Stylist AI đang xếp lịch tuần cho bạn…
          </h2>
          <p className="m-0 max-w-md text-sm text-umber">
            Đang đối chiếu thời tiết {cityLabel(memory.cityId)}, tránh lặp món chính giữa các ngày liền kề và giữ đúng gu bạn đã chọn.
          </p>
        </div>
      ) : !wardrobeReady ? (
        <div className="flex min-h-[360px] flex-col items-center justify-center rounded-3xl border border-sand bg-surface p-8 text-center">
          <div className="flex h-14 w-14 items-center justify-center rounded-full bg-terra-wash text-terra-ink">
            <Shirt className="h-7 w-7" aria-hidden="true" />
          </div>
          <h2 className="mt-4 mb-1.5 font-serif text-2xl font-medium text-ink">
            Tủ đồ chưa đủ món để ghép bộ
          </h2>
          <p className="m-0 max-w-md text-sm text-umber">
            Cần ít nhất 1 cặp <strong>Áo + Quần/Chân váy</strong> hoặc{' '}
            <strong>Váy liền + Giày</strong> trong tủ đồ để AI lên lịch cả tuần cho bạn.
          </p>
          <div className="mt-6 flex flex-wrap items-center justify-center gap-3">
            <button
              type="button"
              onClick={() => void handleQuickSeedSamples('women')}
              disabled={seedingSample}
              className="btn-primary"
            >
              {seedingSample ? <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" /> : null}
              <span>Nạp tủ mẫu Nữ (20 món)</span>
            </button>
            <button
              type="button"
              onClick={() => void handleQuickSeedSamples('men')}
              disabled={seedingSample}
              className="btn-secondary"
            >
              <span>Nạp tủ mẫu Nam (18 món)</span>
            </button>
            <Link to="/app/closet" className="btn-ghost">
              Quay lại Tủ đồ
            </Link>
          </div>
        </div>
      ) : !activePlan || !currentDay ? (
        <div className="flex min-h-[380px] flex-col items-center justify-center rounded-3xl border border-sand bg-surface p-8 text-center">
          <div className="flex h-14 w-14 items-center justify-center rounded-full bg-terra-wash text-terra-ink">
            <CalendarDays className="h-7 w-7" aria-hidden="true" />
          </div>
          <h2 className="mt-4 mb-1.5 font-serif text-2xl font-medium text-ink">
            Chưa có lịch phối đồ nào
          </h2>
          <p className="m-0 max-w-md text-sm text-umber">
            Chọn số ngày từ 3 đến 7 ngày, thành phố thời tiết và gu ăn mặc để Stylist AI chuẩn bị sẵn trang phục mỗi sáng cho bạn.
          </p>
          <button
            type="button"
            onClick={() => setConfigOpen(true)}
            className="btn-primary mt-6"
          >
            <Sparkles className="h-4 w-4" aria-hidden="true" />
            <span>Tạo lịch phối tuần đầu tiên</span>
          </button>
        </div>
      ) : (
        <div className="space-y-5">
          {/* Compact 3–7 Day Strip */}
          <div
            role="tablist"
            aria-label="Chọn ngày trong tuần"
            className="flex gap-2 overflow-x-auto pb-1 no-scrollbar lg:grid lg:grid-cols-7"
          >
            {activePlan.days.map((dayItem, idx) => {
              const selected = idx === selectedDayIndex;
              const label = formatVietnameseDayLabel(dayItem.date);
              const dayWorn = Boolean(dayItem.wornAt);
              return (
                <button
                  key={dayItem.date}
                  type="button"
                  role="tab"
                  aria-selected={selected}
                  onClick={() => handleSelectDay(idx)}
                  className={`flex min-h-[64px] min-w-[92px] shrink-0 flex-col justify-between rounded-2xl border px-3.5 py-2.5 text-left transition-all cursor-pointer lg:min-w-0 ${
                    selected
                      ? 'border-espresso bg-espresso text-alabaster shadow-xs'
                      : 'border-sand bg-surface text-ink hover:border-terra/50 hover:bg-stone/50'
                  }`}
                >
                  <div className="flex w-full items-center justify-between gap-1.5">
                    <span className="text-xs font-semibold tracking-wide">
                      {label.shortWeekday}
                    </span>
                    {dayWorn && (
                      <span
                        aria-label="Đã mặc"
                        className={`flex h-4 w-4 items-center justify-center rounded-full ${
                          selected ? 'bg-sage text-alabaster' : 'bg-sage-mist text-sage'
                        }`}
                      >
                        <Check className="h-2.5 w-2.5" aria-hidden="true" />
                      </span>
                    )}
                  </div>
                  <div className="flex w-full items-baseline justify-between gap-2 tabular-nums">
                    <span
                      className={`text-xs ${
                        selected ? 'text-alabaster/80' : 'text-umber'
                      }`}
                    >
                      {label.shortDate}
                    </span>
                    {dayItem.weather && (
                      <span
                        className={`text-xs font-medium ${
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

          {/* 1 Large Magazine Page */}
          <PlannerMagazinePage
            day={currentDay}
            dayIndex={selectedDayIndex}
            totalDays={activePlan.days.length}
            flipDirection={flipDirection}
            flipVersion={flipVersion}
            wardrobeItems={items}
            itemsById={itemsById}
            isLiked={isOutfitLiked(memory, currentDay.look.itemIds)}
            isDraft={hasUnsavedDraft}
            isSwapping={isSwapping}
            isMutating={isMutating}
            onSwapDay={handleSwapDay}
            onMarkWorn={handleMarkWorn}
            onToggleLike={handleToggleLike}
            onSendToTryOn={handleSendToTryOn}
            onReplaceGarment={handleReplaceGarment}
            onAddGarment={handleAddGarment}
            onRemoveGarment={handleRemoveGarment}
            onCommitInlineEdits={handleCommitInlineEdits}
            onCancelInlineEdits={handleCancelInlineEdits}
          />
        </div>
      )}

      {/* Config & Style Memory Drawer */}
      <PlannerConfigDrawer
        open={configOpen}
        onClose={() => setConfigOpen(false)}
        dayCount={dayCount}
        onDayCountChange={setDayCount}
        occasion={occasion}
        onOccasionChange={setOccasion}
        note={note}
        onNoteChange={setNote}
        memory={memory}
        onSelectCity={(cityId) => void persistMemory({ ...memory, cityId })}
        onSelectPreset={(stylePreset: StylePresetKey) =>
          void persistMemory({ ...memory, stylePreset })
        }
        onTogglePreferredColor={handleTogglePreferredColor}
        onRemoveLikedOutfit={(targetIds) =>
          void persistMemory({
            ...memory,
            likedOutfits: memory.likedOutfits.filter(
              (existing) => !sameIdSet(existing, targetIds),
            ),
          })
        }
        onToggleAvoidedItem={handleToggleAvoidedItem}
        itemsById={itemsById}
        wardrobeItems={items}
        canMakeOutfit={wardrobeReady}
        isGenerating={isGenerating}
        onGenerate={handleGenerateWeek}
      />

      {/* Bottom Toast */}
      <AnimatePresence>
        {statusToast && (
          <motion.div
            initial={prefersReduced ? { opacity: 0 } : { opacity: 0, y: 12 }}
            animate={prefersReduced ? { opacity: 1 } : { opacity: 1, y: 0 }}
            exit={prefersReduced ? { opacity: 0 } : { opacity: 0, y: 8 }}
            transition={{ duration: prefersReduced ? 0 : 0.2 }}
            role="status"
            aria-live="polite"
            className="fixed bottom-24 left-1/2 z-50 w-[min(92vw,420px)] -translate-x-1/2 rounded-full border border-sand bg-espresso px-5 py-3 text-center text-sm font-medium text-alabaster shadow-lg md:bottom-6"
          >
            {statusToast}
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}
