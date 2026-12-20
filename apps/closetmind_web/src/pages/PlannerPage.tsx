import { useEffect, useMemo, useRef, useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import {
  AtelierScanBeam,
  Magnetic,
  ShimmerCta,
} from '../components/motion/AtelierMotion';
import { StylistRobotLoadingCard } from '../components/app/StoryLoadingStages';
import {
  AlertCircle,
  CalendarDays,
  Check,
  Loader2,
  Luggage,
  Shirt,
  SlidersHorizontal,
  Sparkles,
  Users,
  X,
} from 'lucide-react';
import { useAuth } from '../auth/AuthContext';
import {
  buildSampleGarments,
  type GarmentItem,
  type SampleWardrobePack,
} from '../data/sampleGarments';
import { seedSampleGarments, watchGarments } from '../data/wardrobeRepo';
import { createRoomWithOutfits } from '../data/fittingRoomRepo';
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
  parseDateKey,
  presetLabel,
  sameIdSet,
  sanitizeStyleMemory,
  toDateKey,
  type GenderPreferenceKey,
  type PlannerOccasion,
  type StyleMemory,
  type StylePresetKey,
  type WeeklyDayPlan,
  type WeeklyPlan,
} from '../data/plannerModels';
import {
  commitQuickOutfitWorn,
  commitWeeklyDayWorn,
  saveStyleMemory,
  saveWeeklyPlan,
  watchStyleMemory,
  watchWeeklyPlan,
} from '../data/plannerRepo';
import {
  DEFAULT_PACKING_MODE,
  MAX_PACKING_CONCEPTS,
  recomputePackingStats,
  type PackingModeKey,
  type TravelPackingPlan,
} from '../data/packingModels';
import {
  deletePackingPlan,
  savePackingPlan,
  updatePackingCheckedItems,
  watchPackingPlan,
} from '../data/packingRepo';
import {
  buildPreviewSwapOutfit,
  buildPreviewWeeklyPlan,
  generateWeeklyPlan,
  swapWeeklyDay,
} from '../lib/plannerService';
import { generateTravelPack, swapTravelDay } from '../lib/travelPackingService';
import { ApiClientError } from '../lib/apiClient';
import { writeTryOnHandoffIds } from '../data/tryOnModels';
import {
  PlannerConfigDrawer,
  type PlannerDayOverride,
} from '../components/app/PlannerConfigDrawer';
import { PlannerMagazinePage } from '../components/app/PlannerMagazinePage';
import { TravelPackConfigDrawer } from '../components/app/TravelPackConfigDrawer';
import { TravelPackPanel } from '../components/app/TravelPackPanel';
import { TravelSuitcaseStage } from '../components/app/TravelSuitcaseStage';
import type { SuitcaseTagId } from '../components/app/suitcaseHelpers';
import { QuickSuggestDrawer } from '../components/app/QuickSuggestDrawer';
import {
  AiUnderstoodBar,
  ExhaustedRotationBanner,
  MissingItemsCard,
} from '../components/app/FashionAiFeedback';
import {
  isExhaustedStatus,
  type MissingItemAlert,
} from '../data/fashionAiModels';
import { occasionLabel } from '../data/wardrobeCatalog';

export interface PlannerPagePreviewProps {
  initialItems: GarmentItem[];
  initialPlan?: WeeklyPlan | null;
  initialMemory?: StyleMemory;
  greetingNameOverride?: string;
  initialMode?: 'weekly' | 'travel';
  initialTravelPlan?: TravelPackingPlan | null;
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
  const [dayOverrides, setDayOverrides] = useState<PlannerDayOverride[]>(() =>
    Array.from({ length: 7 }, () => ({ occasion: 'work', note: '' })),
  );

  // Travel mode state
  const [activeMode, setActiveMode] = useState<'weekly' | 'travel'>(
    () => preview?.initialMode ?? 'weekly',
  );
  const [travelPlan, setTravelPlan] = useState<TravelPackingPlan | null>(
    () => preview?.initialTravelPlan ?? null,
  );
  const [travelDayIndex, setTravelDayIndex] = useState(0);
  const [activeSuitcaseTag, setActiveSuitcaseTag] = useState<SuitcaseTagId | null>(null);
  const [travelConfigOpen, setTravelConfigOpen] = useState(false);
  const [travelDestination, setTravelDestination] = useState('Đà Lạt');
  const [travelStartDate, setTravelStartDate] = useState(() => toDateKey(new Date()));
  const [travelDayCount, setTravelDayCount] = useState(4);
  const [travelPackingMode, setTravelPackingMode] = useState<PackingModeKey>(DEFAULT_PACKING_MODE);
  const [travelDayOverrides, setTravelDayOverrides] = useState<PlannerDayOverride[]>(() =>
    Array.from({ length: 7 }, () => ({ occasion: 'casual', note: '' })),
  );
  const [travelConcepts, setTravelConcepts] = useState<string[]>(['Cà phê gỗ Vintage']);
  const [travelUserNeeds, setTravelUserNeeds] = useState('');
  const [isGeneratingTravel, setIsGeneratingTravel] = useState(false);
  const [isOpeningRoom, setIsOpeningRoom] = useState(false);
  const [quickOpen, setQuickOpen] = useState(false);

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
  const [weeklyUnderstood, setWeeklyUnderstood] = useState<string[]>([]);
  const [weeklyMissingItems, setWeeklyMissingItems] = useState<MissingItemAlert[]>([]);
  const [weeklyExhaustedDayIndex, setWeeklyExhaustedDayIndex] = useState<number | null>(null);
  const [travelUnderstood, setTravelUnderstood] = useState<string[]>([]);
  const [travelMissingItems, setTravelMissingItems] = useState<MissingItemAlert[]>([]);
  const [travelExhaustedDayIndex, setTravelExhaustedDayIndex] = useState<number | null>(null);

  const preEditSnapshotRef = useRef<{ index: number; day: WeeklyDayPlan } | null>(null);
  const preTravelEditSnapshotRef = useRef<{ index: number; day: WeeklyDayPlan } | null>(null);
  const draftPlanRef = useRef<WeeklyPlan | null>(draftPlan);
  draftPlanRef.current = draftPlan;
  const lastRemotePlanRef = useRef<WeeklyPlan | null>(null);
  const pendingRemotePlanRef = useRef<{ hasValue: boolean; plan: WeeklyPlan | null }>({
    hasValue: false,
    plan: null,
  });
  const pendingRemoteTravelRef = useRef<{
    hasValue: boolean;
    plan: TravelPackingPlan | null;
  }>({ hasValue: false, plan: null });
  const planLoadedRef = useRef(false);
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
    let memoryLoaded = false;
    let weeklyLoaded = false;
    planLoadedRef.current = false;
    lastRemotePlanRef.current = null;
    pendingRemotePlanRef.current = { hasValue: false, plan: null };
    pendingRemoteTravelRef.current = { hasValue: false, plan: null };
    setLoading(true);
    setErrorMessage(null);

    const markReadyIfLoaded = () => {
      if (active && memoryLoaded && weeklyLoaded) {
        setLoading(false);
      }
    };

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

    const unsubMemory = watchStyleMemory(
      user.uid,
      (loadedMemory) => {
        if (!active) return;
        memoryLoaded = true;
        setMemory(loadedMemory);
        markReadyIfLoaded();
      },
      () => {
        if (!active) return;
        memoryLoaded = true;
        setErrorMessage('Không thể tải Gu thời trang đã lưu. Vui lòng kiểm tra kết nối mạng.');
        markReadyIfLoaded();
      },
    );

    const unsubWeekly = watchWeeklyPlan(
      user.uid,
      (incomingPlan) => {
        if (!active) return;
        const wasLoaded = planLoadedRef.current;
        const changedFromLastRemote =
          JSON.stringify(lastRemotePlanRef.current) !== JSON.stringify(incomingPlan);
        lastRemotePlanRef.current = incomingPlan;
        planLoadedRef.current = true;
        weeklyLoaded = true;
        markReadyIfLoaded();

        if (preEditSnapshotRef.current !== null && draftPlanRef.current === null) {
          pendingRemotePlanRef.current = { hasValue: true, plan: incomingPlan };
          if (wasLoaded && changedFromLastRemote) {
            setNoticeMessage('Lịch tuần vừa được cập nhật từ thiết bị khác.');
          }
          return;
        }

        if (draftPlanRef.current !== null) {
          setSavedPlan(incomingPlan);
          if (wasLoaded && changedFromLastRemote) {
            setNoticeMessage('Lịch tuần vừa được cập nhật từ thiết bị khác.');
          }
          return;
        }

        pendingRemotePlanRef.current = { hasValue: false, plan: null };
        setSavedPlan(incomingPlan);
        if (!wasLoaded) {
          setSelectedDayIndex(findInitialDayIndex(incomingPlan));
        } else {
          setSelectedDayIndex((prev) => {
            if (!incomingPlan || incomingPlan.days.length === 0) return 0;
            return prev < incomingPlan.days.length ? prev : incomingPlan.days.length - 1;
          });
        }
      },
      () => {
        if (!active) return;
        weeklyLoaded = true;
        setErrorMessage('Không thể tải lịch tuần đã lưu. Vui lòng kiểm tra kết nối mạng.');
        markReadyIfLoaded();
      },
    );

    const unsubPacking = watchPackingPlan(
      user.uid,
      (nextPack) => {
        if (!active) return;
        if (preTravelEditSnapshotRef.current !== null) {
          pendingRemoteTravelRef.current = { hasValue: true, plan: nextPack };
          return;
        }
        pendingRemoteTravelRef.current = { hasValue: false, plan: null };
        setTravelPlan(nextPack);
        setTravelDayIndex((prev) => {
          if (!nextPack || nextPack.days.length === 0) return 0;
          return prev < nextPack.days.length ? prev : 0;
        });
      },
      () => {},
    );

    return () => {
      active = false;
      unsubscribe();
      unsubMemory();
      unsubWeekly();
      unsubPacking();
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

  const handleOccasionChange = (nextOcc: PlannerOccasion) => {
    setOccasion(nextOcc);
    setDayOverrides((prev) => prev.map((d) => ({ ...d, occasion: nextOcc })));
  };

  const handleDayOverrideChange = (index: number, patch: Partial<PlannerDayOverride>) => {
    setDayOverrides((prev) =>
      prev.map((d, i) => (i === index ? { ...d, ...patch } : d)),
    );
  };

  const handleTravelDayOverrideChange = (
    index: number,
    patch: Partial<PlannerDayOverride>,
  ) => {
    setTravelDayOverrides((prev) =>
      prev.map((d, i) => (i === index ? { ...d, ...patch } : d)),
    );
  };

  const handleToggleTravelConcept = (concept: string) => {
    setTravelConcepts((prev) => {
      if (prev.includes(concept)) return prev.filter((c) => c !== concept);
      if (prev.length >= MAX_PACKING_CONCEPTS) return prev;
      return [...prev, concept];
    });
  };

  const handleGenerateWeek = async () => {
    if (isGenerating || isSwapping || isMutating || !wardrobeReady) return;
    setConfigOpen(false);
    setIsGenerating(true);
    setErrorMessage(null);
    setNoticeMessage(null);
    preEditSnapshotRef.current = null;

    try {
      let nextPlan: WeeklyPlan;
      if (isPreview) {
        nextPlan = buildPreviewWeeklyPlan(items, { dayCount, occasion });
        setWeeklyUnderstood([occasionLabel(occasion), `${dayCount} ngày`]);
        setWeeklyMissingItems([]);
      } else {
        const res = await generateWeeklyPlan({
          items,
          dayCount,
          occasion,
          note,
          dayOverrides: dayOverrides.slice(0, dayCount),
          styleMemory: memory,
        });
        if (res.days.length === 0) {
          setErrorMessage('AI chưa phối được lịch lần này. Vui lòng thử lại.');
          return;
        }
        setWeeklyUnderstood(res.understood);
        setWeeklyMissingItems(res.missingItems);
        nextPlan = {
          days: res.days,
          notice: res.notice,
          createdAt: new Date().toISOString(),
        };
      }
      setWeeklyExhaustedDayIndex(null);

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
        lastRemotePlanRef.current = draftPlan;
      }
      pendingRemotePlanRef.current = { hasValue: false, plan: null };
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
    setWeeklyExhaustedDayIndex(null);
    setSelectedDayIndex(findInitialDayIndex(savedPlan));
    setFlipDirection(-1);
    setFlipVersion((v) => v + 1);
    showToast('Đã giữ lại lịch tuần trước đó.');
  };

  const handleSwapDay = async (opts?: { resetSkipped?: boolean }) => {
    if (!activePlan || !currentDay || isSwapping || isGenerating || isMutating) return;
    setIsSwapping(true);
    setErrorMessage(null);
    setNoticeMessage(null);
    preEditSnapshotRef.current = null;

    const resetSkipped = opts?.resetSkipped === true;
    const baseSkipped = resetSkipped ? [] : currentDay.skippedOutfits;
    const targetDayInput: WeeklyDayPlan = resetSkipped
      ? { ...currentDay, skippedOutfits: [] }
      : currentDay;

    try {
      let swapped: WeeklyDayPlan | null = null;
      let notice: string | null = null;
      let exhausted = false;

      if (isPreview) {
        swapped = buildPreviewSwapOutfit(targetDayInput, items);
        exhausted = !swapped;
      } else {
        const prevIds =
          selectedDayIndex > 0 ? activePlan.days[selectedDayIndex - 1].look.itemIds : null;
        const nextIds =
          selectedDayIndex < activePlan.days.length - 1
            ? activePlan.days[selectedDayIndex + 1].look.itemIds
            : null;
        const res = await swapWeeklyDay({
          items,
          targetDay: targetDayInput,
          styleMemory: memory,
          previousDayItemIds: prevIds,
          nextDayItemIds: nextIds,
        });
        swapped = res.day;
        notice = res.notice;
        if (res.understood.length > 0) setWeeklyUnderstood(res.understood);
        if (res.missingItems.length > 0) setWeeklyMissingItems(res.missingItems);
        exhausted = isExhaustedStatus(res.status) || !swapped;
      }

      if (exhausted || !swapped) {
        setWeeklyExhaustedDayIndex(selectedDayIndex);
        if (notice) setNoticeMessage(notice);
        return;
      }

      setWeeklyExhaustedDayIndex(null);
      const nextSkipped = [...baseSkipped, currentDay.look.itemIds].slice(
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
          lastRemotePlanRef.current = updatedPlan;
        }
        pendingRemotePlanRef.current = { hasValue: false, plan: null };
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
    pendingRemotePlanRef.current = { hasValue: false, plan: null };
    if (!isPreview && user) {
      setIsMutating(true);
      try {
        await saveWeeklyPlan(user.uid, savedPlan);
        lastRemotePlanRef.current = savedPlan;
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
    if (!hasUnsavedDraft && pendingRemotePlanRef.current.hasValue) {
      const remote = pendingRemotePlanRef.current.plan;
      pendingRemotePlanRef.current = { hasValue: false, plan: null };
      setSavedPlan(remote);
      setSelectedDayIndex((prev) => {
        if (!remote || remote.days.length === 0) return 0;
        return prev < remote.days.length ? prev : remote.days.length - 1;
      });
      return;
    }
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
    if (wornIds.length !== currentDay.look.itemIds.length || wornIds.length < 1) {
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
    if (ids.length < 1) return;
    const liked = isOutfitLiked(memory, ids);
    const rest = memory.likedOutfits.filter((existing) => !sameIdSet(existing, ids));
    const nextLiked = liked ? rest : [ids, ...rest].slice(0, MAX_LIKED_OUTFITS);
    await persistMemory({ ...memory, likedOutfits: nextLiked });
    showToast(liked ? 'Đã bỏ khỏi bộ yêu thích.' : 'Đã lưu bộ này vào Gu thời trang.');
  };

  const handleSendToTryOn = () => {
    if (!currentDay || currentDay.look.itemIds.length === 0) return;
    writeTryOnHandoffIds(currentDay.look.itemIds);
    navigate(import.meta.env.DEV && isPreview ? '/dev/tryon-preview' : '/app/try-on', {
      state: { tryOnItemIds: [...currentDay.look.itemIds] },
    });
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

  // --- Travel Packing handlers ---
  const handleSelectTravelDay = (nextIdx: number) => {
    if (!travelPlan || nextIdx < 0 || nextIdx >= travelPlan.days.length) return;
    if (nextIdx === travelDayIndex) return;
    preTravelEditSnapshotRef.current = null;
    setTravelExhaustedDayIndex(null);
    setFlipDirection(nextIdx > travelDayIndex ? 1 : -1);
    setFlipVersion((v) => v + 1);
    setTravelDayIndex(nextIdx);
  };

  const handleGenerateTravelPack = async () => {
    if (isGeneratingTravel || isSwapping || isMutating || !wardrobeReady) return;
    setActiveSuitcaseTag(null);
    setTravelConfigOpen(false);
    setIsGeneratingTravel(true);
    setErrorMessage(null);
    setNoticeMessage(null);
    preTravelEditSnapshotRef.current = null;

    try {
      let nextPack: TravelPackingPlan;
      if (isPreview) {
        const previewWeek = buildPreviewWeeklyPlan(items, {
          dayCount: travelDayCount,
          occasion: 'casual',
        });
        const stats = recomputePackingStats(previewWeek.days, [], itemsById);
        nextPack = {
          destination: travelDestination.trim() || 'Đà Lạt',
          country: 'Việt Nam',
          latitude: 11.94,
          longitude: 108.45,
          vibeSummary:
            'Không khí dịu mát dễ phối nhiều lớp trang phục gọn nhẹ theo concept đã chọn.',
          dressEtiquette: 'Nên mang theo áo khoác mỏng cho buổi tối se lạnh.',
          usedLiveSearch: true,
          sources: [],
          concepts: travelConcepts,
          userNeeds: travelUserNeeds.trim() || null,
          days: previewWeek.days,
          packedItemIds: stats.packedItemIds,
          checkedItemIds: [],
          totalOutfitSlots: stats.totalOutfitSlots,
          savedItemCount: stats.savedItemCount,
          packingMode: travelPackingMode,
          travelProfile: null,
          packingTips: ['Mang thêm áo khoác mỏng dễ phối lớp.'],
          agentSteps: [
            {
              toolName: 'search_destination_context',
              titleVi: 'Tra cứu địa danh & bối cảnh',
              summaryVi: 'Đã tìm bối cảnh Đà Lạt.',
              status: 'ok',
              latencyMs: 320,
            },
          ],
          notice: null,
          createdAt: new Date().toISOString(),
        };
        setTravelUnderstood([travelDestination.trim() || 'Đà Lạt', `${travelDayCount} ngày`]);
        setTravelMissingItems([]);
      } else {
        const res = await generateTravelPack({
          items,
          destination: travelDestination,
          dayCount: travelDayCount,
          defaultOccasion: 'casual',
          dayOverrides: travelDayOverrides.slice(0, travelDayCount),
          concepts: travelConcepts,
          userNeeds: travelUserNeeds,
          styleMemory: memory,
          startDate: parseDateKey(travelStartDate) ?? undefined,
          packingMode: travelPackingMode,
        });
        nextPack = res.plan;
        setTravelUnderstood(res.understood);
        setTravelMissingItems(res.missingItems);
      }
      setTravelExhaustedDayIndex(null);

      if (nextPack.days.length === 0) {
        setErrorMessage('AI chưa xếp được vali lần này. Vui lòng thử lại.');
        return;
      }

      setTravelConfigOpen(false);
      setFlipDirection(1);
      setFlipVersion((v) => v + 1);
      setTravelDayIndex(0);
      setTravelPlan(nextPack);

      if (!isPreview && user) {
        await savePackingPlan(user.uid, nextPack);
      }
      showToast(`Đã xếp xong Vali ${nextPack.destination}!`);
      if (nextPack.notice) setNoticeMessage(nextPack.notice);
    } catch (err) {
      setErrorMessage(
        err instanceof ApiClientError
          ? err.message
          : 'Không thể tạo Vali Du lịch lúc này. Vui lòng thử lại.',
      );
    } finally {
      setIsGeneratingTravel(false);
    }
  };

  const handleToggleTravelChecked = async (itemId: string) => {
    if (!travelPlan) return;
    const prevChecked = travelPlan.checkedItemIds;
    const exists = prevChecked.includes(itemId);
    const nextChecked = exists
      ? prevChecked.filter((id) => id !== itemId)
      : [...prevChecked, itemId];

    setTravelPlan({ ...travelPlan, checkedItemIds: nextChecked });
    if (isPreview || !user) return;
    try {
      await updatePackingCheckedItems(user.uid, nextChecked);
    } catch {
      setTravelPlan((curr) =>
        curr ? { ...curr, checkedItemIds: prevChecked } : curr,
      );
      setErrorMessage('Chưa đồng bộ được dấu tích vali. Vui lòng thử lại.');
    }
  };

  const handleDeleteTravelPlan = async () => {
    if (!travelPlan || isMutating) return;
    const prev = travelPlan;
    setActiveSuitcaseTag(null);
    setTravelPlan(null);
    setTravelDayIndex(0);
    setTravelUnderstood([]);
    setTravelMissingItems([]);
    setTravelExhaustedDayIndex(null);
    if (!isPreview && user) {
      try {
        await deletePackingPlan(user.uid);
        showToast('Đã xóa vali du lịch hiện tại.');
      } catch {
        setTravelPlan(prev);
        setErrorMessage('Chưa xóa được vali trên đám mây. Vui lòng thử lại.');
      }
    }
  };

  const handleSwapTravelDay = async (opts?: { resetSkipped?: boolean }) => {
    if (!travelPlan || isSwapping || isGeneratingTravel || isMutating) return;
    const currentTravelDay = travelPlan.days[travelDayIndex];
    if (!currentTravelDay) return;

    setIsSwapping(true);
    setErrorMessage(null);
    setNoticeMessage(null);
    preTravelEditSnapshotRef.current = null;

    const resetSkipped = opts?.resetSkipped === true;
    const baseSkipped = resetSkipped ? [] : currentTravelDay.skippedOutfits;
    const planForSwap: TravelPackingPlan = resetSkipped
      ? {
          ...travelPlan,
          days: travelPlan.days.map((d, i) =>
            i === travelDayIndex ? { ...d, skippedOutfits: [] } : d,
          ),
        }
      : travelPlan;

    try {
      let swapped: WeeklyDayPlan | null = null;
      let notice: string | null = null;
      let nextSteps = travelPlan.agentSteps;
      let exhausted = false;

      if (isPreview) {
        swapped = buildPreviewSwapOutfit(planForSwap.days[travelDayIndex], items);
        exhausted = !swapped;
      } else {
        const res = await swapTravelDay({
          items,
          plan: planForSwap,
          dayIndex: travelDayIndex,
          styleMemory: memory,
        });
        swapped = res.day;
        notice = res.notice;
        if (res.agentSteps.length > 0) nextSteps = res.agentSteps;
        if (res.understood.length > 0) setTravelUnderstood(res.understood);
        if (res.missingItems.length > 0) setTravelMissingItems(res.missingItems);
        exhausted = isExhaustedStatus(res.status) || !swapped;
      }

      if (exhausted || !swapped) {
        setTravelExhaustedDayIndex(travelDayIndex);
        if (notice) setNoticeMessage(notice);
        return;
      }

      setTravelExhaustedDayIndex(null);
      const nextSkipped = [
        ...baseSkipped,
        currentTravelDay.look.itemIds,
      ].slice(-MAX_SKIPPED_OUTFITS);
      const nextDays = [...travelPlan.days];
      nextDays[travelDayIndex] = {
        ...currentTravelDay,
        look: swapped.look,
        weather: swapped.weather ?? currentTravelDay.weather,
        hasAdjacentRepeat: false,
        isManuallyEdited: false,
        skippedOutfits: nextSkipped,
        wornAt: null,
      };
      const stats = recomputePackingStats(nextDays, travelPlan.checkedItemIds, itemsById);
      const updatedPack: TravelPackingPlan = {
        ...travelPlan,
        days: nextDays,
        packedItemIds: stats.packedItemIds,
        checkedItemIds: stats.checkedItemIds,
        totalOutfitSlots: stats.totalOutfitSlots,
        savedItemCount: stats.savedItemCount,
        agentSteps: nextSteps,
      };

      setTravelPlan(updatedPack);
      if (!isPreview && user) {
        await savePackingPlan(user.uid, updatedPack);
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

  const applyInlineTravelDayEdit = (nextItemIds: string[]) => {
    if (!travelPlan) return;
    const targetDay = travelPlan.days[travelDayIndex];
    if (!targetDay) return;
    if (
      !preTravelEditSnapshotRef.current ||
      preTravelEditSnapshotRef.current.index !== travelDayIndex
    ) {
      preTravelEditSnapshotRef.current = { index: travelDayIndex, day: targetDay };
    }
    const nextDays = [...travelPlan.days];
    nextDays[travelDayIndex] = {
      ...targetDay,
      look: { itemIds: nextItemIds, explanation: '', styleBadges: [] },
      hasAdjacentRepeat: false,
      isManuallyEdited: true,
      wornAt: null,
    };
    const stats = recomputePackingStats(nextDays, travelPlan.checkedItemIds, itemsById);
    setTravelPlan({
      ...travelPlan,
      days: nextDays,
      packedItemIds: stats.packedItemIds,
      checkedItemIds: stats.checkedItemIds,
      totalOutfitSlots: stats.totalOutfitSlots,
      savedItemCount: stats.savedItemCount,
    });
  };

  const handleCommitTravelInlineEdits = async () => {
    preTravelEditSnapshotRef.current = null;
    if (!travelPlan) return;
    pendingRemoteTravelRef.current = { hasValue: false, plan: null };
    if (!isPreview && user) {
      setIsMutating(true);
      try {
        await savePackingPlan(user.uid, travelPlan);
        showToast('Đã lưu chỉnh sửa vali.');
      } catch {
        setErrorMessage('Chưa lưu được chỉnh sửa vali lên đám mây. Vui lòng thử lại.');
      } finally {
        setIsMutating(false);
      }
    } else {
      showToast('Đã lưu chỉnh sửa vali.');
    }
  };

  const handleCancelTravelInlineEdits = () => {
    const snap = preTravelEditSnapshotRef.current;
    preTravelEditSnapshotRef.current = null;
    if (pendingRemoteTravelRef.current.hasValue) {
      const remote = pendingRemoteTravelRef.current.plan;
      pendingRemoteTravelRef.current = { hasValue: false, plan: null };
      setTravelPlan(remote);
      setTravelDayIndex((prev) => {
        if (!remote || remote.days.length === 0) return 0;
        return prev < remote.days.length ? prev : 0;
      });
      return;
    }
    if (!snap || !travelPlan) return;
    const nextDays = [...travelPlan.days];
    if (snap.index >= 0 && snap.index < nextDays.length) {
      nextDays[snap.index] = snap.day;
      const stats = recomputePackingStats(nextDays, travelPlan.checkedItemIds, itemsById);
      setTravelPlan({
        ...travelPlan,
        days: nextDays,
        packedItemIds: stats.packedItemIds,
        checkedItemIds: stats.checkedItemIds,
        totalOutfitSlots: stats.totalOutfitSlots,
        savedItemCount: stats.savedItemCount,
      });
    }
  };

  const handleMarkTravelDayWorn = async () => {
    if (!travelPlan || isMutating) return;
    const day = travelPlan.days[travelDayIndex];
    if (!day || day.wornAt) return;
    const wornIds = day.look.itemIds.filter((id) => validItemIds.has(id));
    if (wornIds.length !== day.look.itemIds.length || wornIds.length < 1) {
      setErrorMessage('Bộ này có món đã bị xóa khỏi tủ nên chưa thể ghi nhận.');
      return;
    }

    const nextDays = [...travelPlan.days];
    nextDays[travelDayIndex] = { ...day, wornAt: new Date().toISOString() };
    const nextPack = { ...travelPlan, days: nextDays };
    setTravelPlan(nextPack);
    if (!isPreview && user) {
      setIsMutating(true);
      try {
        await savePackingPlan(user.uid, nextPack);
        showToast('Đã đánh dấu đã mặc trong chuyến đi.');
      } catch {
        setTravelPlan(travelPlan);
        setErrorMessage('Chưa lưu được trạng thái đã mặc. Vui lòng thử lại.');
      } finally {
        setIsMutating(false);
      }
    } else {
      showToast('Đã đánh dấu đã mặc trong chuyến đi.');
    }
  };

  const handleToggleTravelLike = async () => {
    const day = travelPlan?.days[travelDayIndex];
    if (!day) return;
    const ids = day.look.itemIds.filter((id) => validItemIds.has(id));
    if (ids.length < 1) return;
    const liked = isOutfitLiked(memory, ids);
    const rest = memory.likedOutfits.filter((existing) => !sameIdSet(existing, ids));
    const nextLiked = liked ? rest : [ids, ...rest].slice(0, MAX_LIKED_OUTFITS);
    await persistMemory({ ...memory, likedOutfits: nextLiked });
    showToast(liked ? 'Đã bỏ khỏi bộ yêu thích.' : 'Đã lưu bộ này vào Gu thời trang.');
  };

  const handleSendTravelToTryOn = () => {
    const day = travelPlan?.days[travelDayIndex];
    if (!day || day.look.itemIds.length === 0) return;
    writeTryOnHandoffIds(day.look.itemIds);
    navigate(import.meta.env.DEV && isPreview ? '/dev/tryon-preview' : '/app/try-on', {
      state: { tryOnItemIds: [...day.look.itemIds] },
    });
  };

  // --- Shared Fitting Room Quick Launch ---
  const openFittingRoomWithDays = async (
    title: string,
    daysSlice: readonly WeeklyDayPlan[],
    dayTitlePrefix: string,
  ) => {
    if (isOpeningRoom) return;
    if (isPreview || !user) {
      showToast('Tính năng mở Phòng chung hoạt động khi đăng nhập trực tiếp.');
      return;
    }

    const outfits = daysSlice
      .map((d, i) => {
        const label = formatVietnameseDayLabel(d.date);
        const garments = d.look.itemIds
          .map((id) => itemsById.get(id))
          .filter((g): g is GarmentItem => Boolean(g));
        return {
          title: `${dayTitlePrefix} ${i + 1} (${label.shortDate})`.slice(0, 40),
          garments,
        };
      })
      .filter((o) => o.garments.length > 0)
      .slice(0, 5);

    if (outfits.length === 0) {
      setErrorMessage('Chưa có món đồ hợp lệ để đưa vào Phòng chung.');
      return;
    }

    setIsOpeningRoom(true);
    setErrorMessage(null);
    try {
      const room = await createRoomWithOutfits({
        host: user,
        title,
        outfits,
        allowGuestContribute: true,
      });
      navigate(`/app/rooms/${room.roomCode}`, { state: { openInvite: true } });
    } catch {
      setErrorMessage('Không thể mở Phòng thử đồ chung lúc này. Vui lòng thử lại.');
    } finally {
      setIsOpeningRoom(false);
    }
  };

  const handleOpenRoomForWeek = () => {
    if (!activePlan) return;
    const rotated = [
      ...activePlan.days.slice(selectedDayIndex),
      ...activePlan.days.slice(0, selectedDayIndex),
    ].slice(0, 5);
    void openFittingRoomWithDays(
      `Phối đồ tuần (${activePlan.days.length} ngày)`,
      rotated,
      'Ngày',
    );
  };

  const handleOpenRoomForTravel = () => {
    if (!travelPlan) return;
    const rotated = [
      ...travelPlan.days.slice(travelDayIndex),
      ...travelPlan.days.slice(0, travelDayIndex),
    ].slice(0, 5);
    void openFittingRoomWithDays(
      `Vali ${travelPlan.destination} (${travelPlan.days.length} ngày)`,
      rotated,
      'Ngày',
    );
  };

  const handleAskFriendsSingleDay = (day: WeeklyDayPlan, labelText: string) => {
    void openFittingRoomWithDays(`Góp ý ${labelText}`, [day], 'Bộ');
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
            Chương 02 · Phối đồ
          </p>
          <h1 className="mt-1 mb-0 font-serif text-3xl font-medium text-ink sm:text-4xl">
            {activeMode === 'weekly' ? 'Lịch phối đồ trong tuần' : 'Vali du lịch AI'}
          </h1>
          <p className="mt-1.5 mb-0 text-sm text-umber tabular-nums">
            {activeMode === 'weekly'
              ? `${activePlan ? `${activePlan.days.length} ngày` : `${dayCount} ngày`} · ${cityLabel(memory.cityId)} · ${presetLabel(memory.stylePreset)}`
              : travelPlan
                ? `${travelPlan.destination} · ${travelPlan.days.length} ngày · Gom gọn ${travelPlan.packedItemIds.length} món`
                : 'AI Agent tra cứu địa danh, thời tiết & tối ưu vali gọn nhẹ'}
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2.5">
          {/* Mode Switcher */}
          <div
            role="tablist"
            aria-label="Chế độ phối đồ"
            className="inline-flex rounded-full border border-sand bg-surface p-1"
          >
            <button
              type="button"
              role="tab"
              aria-selected={activeMode === 'weekly'}
              onClick={() => setActiveMode('weekly')}
              className={`relative inline-flex min-h-[40px] items-center gap-1.5 rounded-full px-4 text-xs font-semibold transition-colors active:scale-[0.97] cursor-pointer ${
                activeMode === 'weekly'
                  ? 'text-alabaster'
                  : 'text-umber hover:text-ink'
              }`}
            >
              {activeMode === 'weekly' && (
                <motion.span
                  layoutId="planner-mode-pill"
                  transition={
                    prefersReduced
                      ? { duration: 0 }
                      : { type: 'spring', stiffness: 460, damping: 36 }
                  }
                  aria-hidden="true"
                  className="absolute inset-0 rounded-full bg-espresso"
                />
              )}
              <CalendarDays className="relative z-10 h-3.5 w-3.5" aria-hidden="true" />
              <span className="relative z-10">Lịch tuần</span>
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={activeMode === 'travel'}
              onClick={() => setActiveMode('travel')}
              className={`relative inline-flex min-h-[40px] items-center gap-1.5 rounded-full px-4 text-xs font-semibold transition-colors active:scale-[0.97] cursor-pointer ${
                activeMode === 'travel'
                  ? 'text-alabaster'
                  : 'text-umber hover:text-ink'
              }`}
            >
              {activeMode === 'travel' && (
                <motion.span
                  layoutId="planner-mode-pill"
                  transition={
                    prefersReduced
                      ? { duration: 0 }
                      : { type: 'spring', stiffness: 460, damping: 36 }
                  }
                  aria-hidden="true"
                  className="absolute inset-0 rounded-full bg-espresso"
                />
              )}
              <Luggage className="relative z-10 h-3.5 w-3.5" aria-hidden="true" />
              <span className="relative z-10">Vali du lịch AI</span>
            </button>
          </div>

          {activeMode === 'weekly' ? (
            <>
              <button
                type="button"
                onClick={() => setQuickOpen(true)}
                disabled={isGenerating}
                className="btn-secondary !min-h-[44px]"
              >
                <Sparkles className="h-4 w-4 text-terra-ink" aria-hidden="true" />
                <span>Phối nhanh</span>
              </button>
              {activePlan && (
                <button
                  type="button"
                  onClick={handleOpenRoomForWeek}
                  disabled={isOpeningRoom || isGenerating}
                  className="btn-secondary !min-h-[44px]"
                >
                  {isOpeningRoom ? (
                    <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                  ) : (
                    <Users className="h-4 w-4" aria-hidden="true" />
                  )}
                  <span>Mở phòng chung</span>
                </button>
              )}
              {activePlan ? (
                <button
                  type="button"
                  onClick={() => setConfigOpen(true)}
                  disabled={isGenerating}
                  className="btn-secondary"
                >
                  <SlidersHorizontal className="h-4 w-4" aria-hidden="true" />
                  <span>Tùy chỉnh &amp; Tạo lịch</span>
                </button>
              ) : (
                <Magnetic>
                  <ShimmerCta
                    onClick={() => setConfigOpen(true)}
                    disabled={isGenerating}
                  >
                    <SlidersHorizontal className="h-4 w-4" aria-hidden="true" />
                    <span>Tùy chỉnh &amp; Tạo lịch</span>
                  </ShimmerCta>
                </Magnetic>
              )}
            </>
          ) : null}
        </div>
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
          <AtelierScanBeam
            variant="card"
            label="Đang mở lịch phối đồ của bạn…"
          />
        </div>
      ) : (
        <AnimatePresence mode="wait" initial={false}>
          <motion.div
            key={activeMode}
            initial={
              prefersReduced
                ? { opacity: 0 }
                : { opacity: 0, x: activeMode === 'travel' ? 14 : -14 }
            }
            animate={{ opacity: 1, x: 0 }}
            exit={
              prefersReduced
                ? { opacity: 0 }
                : { opacity: 0, x: activeMode === 'travel' ? -10 : 10 }
            }
            transition={{
              duration: prefersReduced ? 0.1 : 0.2,
              ease: [0.23, 1, 0.32, 1],
            }}
          >
            {activeMode === 'travel' ? (
        !wardrobeReady ? (
          <div className="flex min-h-[360px] flex-col items-center justify-center rounded-3xl border border-sand bg-surface p-8 text-center">
            <div className="flex h-14 w-14 items-center justify-center rounded-full bg-terra-wash text-terra-ink">
              <Shirt className="h-7 w-7" aria-hidden="true" />
            </div>
            <h2 className="mt-4 mb-1.5 font-serif text-2xl font-medium text-ink">
              Tủ đồ chưa đủ món để xếp vali
            </h2>
            <p className="m-0 max-w-md text-sm text-umber">
              Cần ít nhất 1 cặp <strong>Áo + Quần/Chân váy</strong> hoặc{' '}
              <strong>Váy liền</strong> trong tủ đồ để AI xếp vali cho bạn.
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
        ) : (
          <>
            <TravelSuitcaseStage
              plan={travelPlan}
              isGenerating={isGeneratingTravel}
              generatingDestination={travelDestination}
              selectedDayIndex={travelDayIndex}
              itemsById={itemsById}
              activeTag={activeSuitcaseTag}
              onSelectTag={setActiveSuitcaseTag}
              onOpenConfig={() => setTravelConfigOpen(true)}
              onDeletePlan={() => void handleDeleteTravelPlan()}
            />

            {travelPlan && (
              <TravelPackPanel
                activeTag={activeSuitcaseTag}
                onSelectTag={setActiveSuitcaseTag}
                onClose={() => setActiveSuitcaseTag(null)}
                plan={travelPlan}
                selectedDayIndex={travelDayIndex}
                flipDirection={flipDirection}
                flipVersion={flipVersion}
                wardrobeItems={items}
                itemsById={itemsById}
                memory={memory}
                isSwapping={isSwapping}
                isMutating={isMutating}
                isOpeningRoom={isOpeningRoom}
                onSelectDay={handleSelectTravelDay}
                onOpenConfig={() => setTravelConfigOpen(true)}
                onToggleCheckedItem={(id) => void handleToggleTravelChecked(id)}
                onOpenRoomWithTrip={handleOpenRoomForTravel}
                onAskFriendsThisLook={() => {
                  const d = travelPlan.days[travelDayIndex];
                  if (!d) return;
                  handleAskFriendsSingleDay(
                    d,
                    `${travelPlan.destination} · Ngày ${travelDayIndex + 1}`,
                  );
                }}
                onSwapDay={() => void handleSwapTravelDay()}
                understood={travelUnderstood}
                missingItems={travelMissingItems}
                isDayExhausted={travelExhaustedDayIndex === travelDayIndex}
                onResetDaySwap={() => void handleSwapTravelDay({ resetSkipped: true })}
                onMarkWorn={() => void handleMarkTravelDayWorn()}
                onToggleLike={() => void handleToggleTravelLike()}
                onSendToTryOn={handleSendTravelToTryOn}
                onReplaceGarment={(oldId, newId) => {
                  const d = travelPlan.days[travelDayIndex];
                  if (!d || oldId === newId) return;
                  applyInlineTravelDayEdit(
                    d.look.itemIds.map((id) => (id === oldId ? newId : id)),
                  );
                }}
                onAddGarment={(gid) => {
                  const d = travelPlan.days[travelDayIndex];
                  if (!d || d.look.itemIds.includes(gid)) return;
                  applyInlineTravelDayEdit([...d.look.itemIds, gid]);
                }}
                onRemoveGarment={(gid) => {
                  const d = travelPlan.days[travelDayIndex];
                  if (!d) return;
                  applyInlineTravelDayEdit(d.look.itemIds.filter((id) => id !== gid));
                }}
                onCommitInlineEdits={() => void handleCommitTravelInlineEdits()}
                onCancelInlineEdits={handleCancelTravelInlineEdits}
              />
            )}
          </>
        )
      ) : isGenerating ? (
        <StylistRobotLoadingCard
          label={`Stylist AI đang xếp lịch tuần theo thời tiết ${cityLabel(memory.cityId)}…`}
          className="min-h-[290px]"
        />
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
            <strong>Váy liền</strong> trong tủ đồ để AI lên lịch cả tuần cho bạn.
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
          <Magnetic className="mt-6">
            <ShimmerCta onClick={() => setConfigOpen(true)}>
              <Sparkles className="h-4 w-4" aria-hidden="true" />
              <span>Tạo lịch phối tuần đầu tiên</span>
            </ShimmerCta>
          </Magnetic>
        </div>
      ) : (
        <div className="space-y-5">
          <AiUnderstoodBar items={weeklyUnderstood} />

          {weeklyExhaustedDayIndex === selectedDayIndex && (
            <ExhaustedRotationBanner
              message={noticeMessage}
              busy={isSwapping}
              onReset={() => void handleSwapDay({ resetSkipped: true })}
            />
          )}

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
                  className={`relative flex min-h-[64px] min-w-[92px] shrink-0 flex-col justify-between rounded-2xl border px-3.5 py-2.5 text-left transition-colors cursor-pointer active:scale-[0.97] lg:min-w-0 ${
                    selected
                      ? 'border-espresso text-alabaster'
                      : 'border-sand bg-surface text-ink hover:border-terra/50 hover:bg-stone/50'
                  }`}
                >
                  {selected && (
                    <motion.span
                      layoutId="planner-day-strip-pill"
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
                  <div className="relative z-10 flex w-full items-baseline justify-between gap-2 tabular-nums">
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
            onAskFriendsThisLook={() => {
              const label = formatVietnameseDayLabel(currentDay.date);
              handleAskFriendsSingleDay(currentDay, `${label.shortWeekday} ${label.shortDate}`);
            }}
            isOpeningRoom={isOpeningRoom}
            onPrevDay={() => handleSelectDay(Math.max(0, selectedDayIndex - 1))}
            onNextDay={() =>
              handleSelectDay(Math.min(activePlan.days.length - 1, selectedDayIndex + 1))
            }
          />

          <MissingItemsCard items={weeklyMissingItems} />
        </div>
      )}
          </motion.div>
        </AnimatePresence>
      )}

      {/* Config & Style Memory Drawer */}
      <PlannerConfigDrawer
        open={configOpen}
        onClose={() => setConfigOpen(false)}
        dayCount={dayCount}
        onDayCountChange={setDayCount}
        occasion={occasion}
        onOccasionChange={handleOccasionChange}
        note={note}
        onNoteChange={setNote}
        dayOverrides={dayOverrides}
        onDayOverrideChange={handleDayOverrideChange}
        memory={memory}
        onSelectCity={(cityId) => void persistMemory({ ...memory, cityId })}
        onSelectPreset={(stylePreset: StylePresetKey) =>
          void persistMemory({ ...memory, stylePreset })
        }
        onSelectGenderPreference={(genderPreference: GenderPreferenceKey) =>
          void persistMemory({ ...memory, genderPreference })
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

      {/* Travel Packing Config Drawer */}
      <TravelPackConfigDrawer
        open={travelConfigOpen}
        onClose={() => setTravelConfigOpen(false)}
        destination={travelDestination}
        onDestinationChange={setTravelDestination}
        startDate={travelStartDate}
        onStartDateChange={setTravelStartDate}
        dayCount={travelDayCount}
        onDayCountChange={setTravelDayCount}
        packingMode={travelPackingMode}
        onPackingModeChange={setTravelPackingMode}
        dayOverrides={travelDayOverrides}
        onDayOverrideChange={handleTravelDayOverrideChange}
        concepts={travelConcepts}
        onToggleConcept={handleToggleTravelConcept}
        userNeeds={travelUserNeeds}
        onUserNeedsChange={setTravelUserNeeds}
        stylePreset={memory.stylePreset}
        onSelectPreset={(stylePreset: StylePresetKey) =>
          void persistMemory({ ...memory, stylePreset })
        }
        wardrobeItems={items}
        canMakeOutfit={wardrobeReady}
        isGenerating={isGeneratingTravel}
        onGenerate={() => void handleGenerateTravelPack()}
      />

      {/* Quick Outfit Suggestion Drawer */}
      <QuickSuggestDrawer
        open={quickOpen}
        onClose={() => setQuickOpen(false)}
        isPreview={isPreview}
        items={items}
        itemsById={itemsById}
        memory={memory}
        canMakeOutfit={wardrobeReady}
        hasWeeklyPlan={Boolean(activePlan)}
        isMutating={isMutating}
        onToggleLike={(itemIds) => {
          const valid = itemIds.filter((id) => itemsById.has(id));
          if (valid.length < 1) return;
          const rest = memory.likedOutfits.filter((e) => !sameIdSet(e, valid));
          const liked = isOutfitLiked(memory, valid) ? rest : [valid, ...rest];
          void persistMemory({ ...memory, likedOutfits: liked });
        }}
        onMarkWorn={async (look) => {
          if (isPreview || !user) {
            showToast('Đã ghi nhận lượt mặc hôm nay (xem thử).');
            return true;
          }
          const validIds = look.itemIds.filter((id) => itemsById.has(id));
          if (validIds.length < 1) return false;
          setIsMutating(true);
          try {
            const nextMemory = sanitizeStyleMemory(
              {
                ...memory,
                likedOutfits: [
                  validIds,
                  ...memory.likedOutfits.filter((e) => !sameIdSet(e, validIds)),
                ],
                avoidedItemIds: memory.avoidedItemIds.filter(
                  (id) => !validIds.includes(id),
                ),
              },
              new Set(itemsById.keys()),
            );
            await commitQuickOutfitWorn(user.uid, {
              garmentIds: validIds,
              memory: nextMemory,
            });
            setMemory(nextMemory);
            showToast('Đã ghi nhận lượt mặc hôm nay.');
            return true;
          } catch {
            setErrorMessage('Không thể ghi nhận lượt mặc lúc này. Vui lòng thử lại.');
            return false;
          } finally {
            setIsMutating(false);
          }
        }}
        onSendToTryOn={(itemIds) => {
          writeTryOnHandoffIds(itemIds);
          navigate(import.meta.env.DEV && isPreview ? '/dev/tryon-preview' : '/app/try-on', {
            state: { tryOnItemIds: [...itemIds] },
          });
        }}
        onApplyToSelectedDay={async (look) => {
          if (!activePlan || selectedDayIndex >= activePlan.days.length) return;
          const days = activePlan.days.map((d, idx) =>
            idx === selectedDayIndex
              ? {
                  ...d,
                  look,
                  hasAdjacentRepeat: false,
                  isManuallyEdited: false,
                  wornAt: null,
                }
              : d,
          );
          const updated: WeeklyPlan = { ...activePlan, days };
          if (hasUnsavedDraft) {
            setDraftPlan(updated);
          } else {
            setSavedPlan(updated);
            if (!isPreview && user) {
              await saveWeeklyPlan(user.uid, updated);
            }
          }
          showToast('Đã áp dụng bộ phối nhanh cho ngày đang chọn.');
        }}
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
