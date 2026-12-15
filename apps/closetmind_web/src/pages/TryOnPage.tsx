import { useEffect, useMemo, useRef, useState, type ChangeEvent } from 'react';
import { Link, useLocation } from 'react-router-dom';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { Magnetic, ShimmerCta } from '../components/motion/AtelierMotion';
import {
  AlertCircle,
  Check,
  ImagePlus,
  Info,
  Loader2,
  Shirt,
  Sparkles,
  Trash2,
  UserRound,
  X,
} from 'lucide-react';
import { useAuth } from '../auth/AuthContext';
import { TryOnConsentDialog } from '../components/app/TryOnConsentDialog';
import {
  TryOnMirrorStage,
  type TryOnRunStage,
} from '../components/app/TryOnMirrorStage';
import {
  buildSampleGarments,
  type GarmentItem,
  type SampleWardrobePack,
} from '../data/sampleGarments';
import {
  applyTryOnSlotSelection,
  buildTryOnCacheKey,
  consumeTryOnHandoffIds,
  extractTryOnRouteStateIds,
  isTryOnClothingSupported,
  MAX_TRY_ON_ITEMS,
  resolveTryOnHandoff,
  TRY_ON_FILTER_CATEGORIES,
  TRY_ON_MODEL_PRESETS,
  upsertTryOnHistory,
  type TryOnHistoryEntry,
  type TryOnModelPresetId,
  type TryOnPersonMode,
} from '../data/tryOnModels';
import { ALL_CATEGORY, categoryLabel } from '../data/wardrobeCatalog';
import {
  resolveGarmentImageUrl,
  seedSampleGarments,
  watchGarments,
} from '../data/wardrobeRepo';
import { ApiClientError } from '../lib/apiClient';
import { prepareGarmentImage } from '../lib/imagePrepare';
import {
  loadPresetPersonBlob,
  runPreviewTryOnMock,
  runTryOnRequest,
} from '../lib/tryOnService';

export interface TryOnPagePreviewProps {
  initialItems: GarmentItem[];
  greetingNameOverride?: string;
}

interface PersonalPhotoState {
  blob: Blob;
  objectUrl: string;
  filename: string;
  fingerprint: string;
}

export function TryOnPage({ preview }: { preview?: TryOnPagePreviewProps } = {}) {
  const { user } = useAuth();
  const location = useLocation();
  const prefersReduced = useReducedMotion();
  const isPreview = Boolean(preview);

  const [items, setItems] = useState<GarmentItem[]>(() => preview?.initialItems ?? []);
  const [wardrobeLoaded, setWardrobeLoaded] = useState<boolean>(() => Boolean(preview));
  const [wardrobeError, setWardrobeError] = useState<string | null>(null);

  const [selectedIds, setSelectedIds] = useState<string[]>([]);
  const [categoryFilter, setCategoryFilter] = useState<string>(ALL_CATEGORY);

  const [personMode, setPersonMode] = useState<TryOnPersonMode>('model');
  const [selectedModelId, setSelectedModelId] = useState<TryOnModelPresetId>('female');
  const [personalPhoto, setPersonalPhoto] = useState<PersonalPhotoState | null>(null);
  const [personalConsented, setPersonalConsented] = useState(false);
  const [preparingPhoto, setPreparingPhoto] = useState(false);
  const [seedingSample, setSeedingSample] = useState(false);

  const [consentDialogOpen, setConsentDialogOpen] = useState(false);
  const [runStage, setRunStage] = useState<TryOnRunStage>('idle');
  const [history, setHistory] = useState<TryOnHistoryEntry[]>([]);
  const [activeHistoryId, setActiveHistoryId] = useState<string | null>(null);

  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [noticeMessage, setNoticeMessage] = useState<string | null>(null);
  const [statusToast, setStatusToast] = useState<string | null>(null);

  const fileInputRef = useRef<HTMLInputElement>(null);
  const handoffAppliedRef = useRef(false);
  const requestSeqRef = useRef(0);
  const abortControllerRef = useRef<AbortController | null>(null);
  const toastTimerRef = useRef<number | null>(null);
  const liveBlobUrlsRef = useRef<Set<string>>(new Set());

  const registerBlobUrl = (url: string) => {
    liveBlobUrlsRef.current.add(url);
  };

  const revokeBlobUrl = (url: string | null | undefined) => {
    if (!url || !url.startsWith('blob:')) return;
    if (liveBlobUrlsRef.current.has(url)) {
      liveBlobUrlsRef.current.delete(url);
    }
    URL.revokeObjectURL(url);
  };

  const showToast = (msg: string) => {
    setStatusToast(msg);
    if (toastTimerRef.current !== null) {
      window.clearTimeout(toastTimerRef.current);
    }
    toastTimerRef.current = window.setTimeout(() => setStatusToast(null), 3200);
  };

  useEffect(() => {
    return () => {
      abortControllerRef.current?.abort();
      if (toastTimerRef.current !== null) {
        window.clearTimeout(toastTimerRef.current);
      }
      for (const url of liveBlobUrlsRef.current) {
        URL.revokeObjectURL(url);
      }
      liveBlobUrlsRef.current.clear();
    };
  }, []);

  useEffect(() => {
    if (isPreview) return;
    if (!user) return;
    setWardrobeLoaded(false);
    const unsub = watchGarments(
      user.uid,
      (nextItems) => {
        setItems(nextItems);
        setWardrobeLoaded(true);
        setWardrobeError(null);
      },
      () => {
        setWardrobeLoaded(true);
        setWardrobeError('Chưa tải được tủ đồ từ đám mây. Vui lòng thử lại.');
      },
    );
    return () => unsub();
  }, [isPreview, user]);

  const supportedGarments = useMemo(
    () => items.filter(isTryOnClothingSupported),
    [items],
  );

  // One-time handoff consumption or smart initial selection once wardrobe loads
  useEffect(() => {
    if (!wardrobeLoaded || handoffAppliedRef.current) return;
    handoffAppliedRef.current = true;

    const storageIds = consumeTryOnHandoffIds();
    const routeIds = extractTryOnRouteStateIds(location.state);
    const pendingIds = routeIds ?? storageIds;
    if (pendingIds && pendingIds.length > 0) {
      const resolved = resolveTryOnHandoff(pendingIds, items);
      if (resolved.selected.length > 0) {
        setSelectedIds(resolved.selected.map((g) => g.id));
        if (resolved.skippedUnsupportedCount > 0) {
          setNoticeMessage(
            'Đã chọn sẵn phần quần áo vừa gửi sang (giày và phụ kiện tạm chưa hỗ trợ thử AI).',
          );
        }
        return;
      }
      if (resolved.skippedUnsupportedCount > 0) {
        setNoticeMessage(
          'Món bạn vừa chọn thuộc nhóm giày/phụ kiện nên tạm chưa thử AI được. Bạn có thể chọn quần áo bên dưới.',
        );
      }
    }

    if (supportedGarments.length > 0) {
      setSelectedIds([supportedGarments[0].id]);
    }
  }, [wardrobeLoaded, items, supportedGarments, location.state]);

  // Keep selectedIds valid if wardrobe items change
  useEffect(() => {
    if (!wardrobeLoaded) return;
    const validIds = new Set(supportedGarments.map((g) => g.id));
    setSelectedIds((prev) => {
      const next = prev.filter((id) => validIds.has(id));
      return next.length === prev.length ? prev : next;
    });
  }, [wardrobeLoaded, supportedGarments]);

  const selectedGarments = useMemo(() => {
    const byId = new Map<string, GarmentItem>();
    for (const item of supportedGarments) {
      byId.set(item.id, item);
    }
    return selectedIds
      .map((id) => byId.get(id))
      .filter((item): item is GarmentItem => Boolean(item));
  }, [supportedGarments, selectedIds]);

  const categoryCounts = useMemo(() => {
    const counts: Record<string, number> = { [ALL_CATEGORY]: supportedGarments.length };
    for (const cat of TRY_ON_FILTER_CATEGORIES) {
      if (cat !== ALL_CATEGORY) counts[cat] = 0;
    }
    for (const item of supportedGarments) {
      counts[item.category] = (counts[item.category] ?? 0) + 1;
    }
    return counts;
  }, [supportedGarments]);

  const filteredGarments = useMemo(() => {
    if (categoryFilter === ALL_CATEGORY) return supportedGarments;
    return supportedGarments.filter((g) => g.category === categoryFilter);
  }, [supportedGarments, categoryFilter]);

  const activePreset = useMemo(
    () =>
      TRY_ON_MODEL_PRESETS.find((m) => m.id === selectedModelId) ??
      TRY_ON_MODEL_PRESETS[0],
    [selectedModelId],
  );

  const activeEntry = useMemo(
    () => history.find((entry) => entry.id === activeHistoryId) ?? null,
    [history, activeHistoryId],
  );

  const isRunning = runStage !== 'idle';

  const cancelOngoingRun = () => {
    if (abortControllerRef.current) {
      abortControllerRef.current.abort();
      abortControllerRef.current = null;
    }
    requestSeqRef.current++;
    setRunStage('idle');
  };

  const handleToggleGarment = (item: GarmentItem) => {
    if (isRunning) cancelOngoingRun();
    setErrorMessage(null);
    const next = applyTryOnSlotSelection(selectedGarments, item, MAX_TRY_ON_ITEMS);
    setSelectedIds(next.map((g) => g.id));
  };

  const handleClearSelection = () => {
    if (isRunning) cancelOngoingRun();
    setSelectedIds([]);
    setErrorMessage(null);
  };

  const handleSelectMode = (nextMode: TryOnPersonMode) => {
    if (personMode === nextMode) return;
    if (isRunning) cancelOngoingRun();
    setPersonMode(nextMode);
    setErrorMessage(null);
  };

  const handleSelectPreset = (id: TryOnModelPresetId) => {
    if (isRunning) cancelOngoingRun();
    setPersonMode('model');
    setSelectedModelId(id);
    setErrorMessage(null);
  };

  const handlePickPersonalPhoto = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;

    if (isRunning) cancelOngoingRun();
    setPreparingPhoto(true);
    setErrorMessage(null);

    try {
      const prepared = await prepareGarmentImage(file);
      const objectUrl = URL.createObjectURL(prepared.blob);
      registerBlobUrl(objectUrl);

      setPersonalPhoto((prev) => {
        if (prev?.objectUrl) revokeBlobUrl(prev.objectUrl);
        return {
          blob: prepared.blob,
          objectUrl,
          filename: prepared.filename,
          fingerprint: `${file.name}:${file.size}:${prepared.blob.size}:${Date.now()}`,
        };
      });
      setPersonMode('personal');
      setPersonalConsented(false);
    } catch (err) {
      setErrorMessage(
        err instanceof Error
          ? err.message
          : 'Không thể đọc ảnh cá nhân này. Vui lòng chọn ảnh khác.',
      );
    } finally {
      setPreparingPhoto(false);
    }
  };

  const handleClearPersonalPhoto = () => {
    if (isRunning) cancelOngoingRun();
    setPersonalPhoto((prev) => {
      if (prev?.objectUrl) revokeBlobUrl(prev.objectUrl);
      return null;
    });
    setPersonalConsented(false);
    setErrorMessage(null);
  };

  const currentPersonKey =
    personMode === 'model'
      ? `model:${activePreset.id}`
      : personalPhoto
        ? `personal:${personalPhoto.fingerprint}`
        : 'personal:none';

  const currentPersonLabel =
    personMode === 'model' ? activePreset.label : 'Ảnh của bạn';

  const currentPersonPreviewUrl =
    personMode === 'model' ? activePreset.assetPath : (personalPhoto?.objectUrl ?? null);

  const canTriggerTryOn =
    !isRunning &&
    !preparingPhoto &&
    selectedGarments.length > 0 &&
    (personMode === 'model' || personalPhoto !== null);

  const executeTryOn = async (consentOverride = false) => {
    if (selectedGarments.length === 0) {
      setErrorMessage('Hãy chọn ít nhất 1 món đồ để mặc thử.');
      return;
    }

    if (personMode === 'personal') {
      if (!personalPhoto) {
        setErrorMessage('Hãy chọn ảnh của bạn trước khi bấm mặc thử.');
        return;
      }
      if (!personalConsented && !consentOverride) {
        setConsentDialogOpen(true);
        return;
      }
    }

    const cacheKey = buildTryOnCacheKey(currentPersonKey, selectedGarments);
    const cached = history.find((entry) => entry.cacheKey === cacheKey);
    if (cached) {
      setActiveHistoryId(cached.id);
      setErrorMessage(null);
      showToast('Hiển thị lại kết quả vừa thử trong phiên.');
      return;
    }

    abortControllerRef.current?.abort();
    const controller = new AbortController();
    abortControllerRef.current = controller;
    const seq = ++requestSeqRef.current;

    setErrorMessage(null);
    setRunStage('preparing');
    if (typeof window !== 'undefined') {
      window.scrollTo({ top: 0, behavior: prefersReduced ? 'auto' : 'smooth' });
    }

    try {
      const result = isPreview
        ? await runPreviewTryOnMock({
            signal: controller.signal,
            onStage: (stage) => {
              if (seq === requestSeqRef.current) setRunStage(stage);
            },
          })
        : await (async () => {
            const personPayload =
              personMode === 'model'
                ? await loadPresetPersonBlob(activePreset, controller.signal)
                : {
                    blob: personalPhoto!.blob,
                    filename: personalPhoto!.filename,
                  };
            if (seq !== requestSeqRef.current || controller.signal.aborted) {
              throw new DOMException('Aborted', 'AbortError');
            }
            return runTryOnRequest({
              personBlob: personPayload.blob,
              personFilename: personPayload.filename,
              garments: selectedGarments,
              signal: controller.signal,
              onStage: (stage) => {
                if (seq === requestSeqRef.current) setRunStage(stage);
              },
            });
          })();

      if (seq !== requestSeqRef.current || controller.signal.aborted) return;

      const resultUrl = URL.createObjectURL(result.blob);
      registerBlobUrl(resultUrl);

      let beforeUrl = activePreset.assetPath;
      let beforeIsBlob = false;
      if (personMode === 'personal' && personalPhoto) {
        beforeUrl = URL.createObjectURL(personalPhoto.blob);
        registerBlobUrl(beforeUrl);
        beforeIsBlob = true;
      }

      const newEntry: TryOnHistoryEntry = {
        id: `tryon_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`,
        cacheKey,
        personLabel: currentPersonLabel,
        personMode,
        modelId: personMode === 'model' ? activePreset.id : null,
        garmentIds: selectedGarments.map((g) => g.id),
        garmentNames: selectedGarments.map((g) => g.name),
        beforeUrl,
        resultUrl,
        beforeIsBlob,
        resultIsBlob: true,
        createdAt: Date.now(),
      };

      setHistory((prev) => {
        const { entries, evicted } = upsertTryOnHistory(prev, newEntry);
        for (const old of evicted) {
          if (old.resultIsBlob) revokeBlobUrl(old.resultUrl);
          if (old.beforeIsBlob) revokeBlobUrl(old.beforeUrl);
        }
        return entries;
      });
      setActiveHistoryId(newEntry.id);
      setRunStage('idle');
      abortControllerRef.current = null;
      showToast('Hoàn tất mặc thử AI.');
    } catch (err) {
      if (err instanceof DOMException && err.name === 'AbortError') {
        return;
      }
      if (seq !== requestSeqRef.current) return;
      setRunStage('idle');
      abortControllerRef.current = null;
      setErrorMessage(
        err instanceof ApiClientError
          ? err.message
          : 'Không thể thử đồ lúc này. Vui lòng thử lại sau ít giây.',
      );
    }
  };

  const handlePrimaryTryOnClick = () => {
    if (!canTriggerTryOn) return;
    if (personMode === 'personal' && personalPhoto && !personalConsented) {
      setConsentDialogOpen(true);
      return;
    }
    void executeTryOn(false);
  };

  const handleConfirmConsent = () => {
    setPersonalConsented(true);
    setConsentDialogOpen(false);
    void executeTryOn(true);
  };

  const handleDownloadResult = (entry: TryOnHistoryEntry) => {
    const now = new Date();
    const stamp = `${now.getFullYear()}${String(now.getMonth() + 1).padStart(2, '0')}${String(
      now.getDate(),
    ).padStart(2, '0')}-${String(now.getHours()).padStart(2, '0')}${String(
      now.getMinutes(),
    ).padStart(2, '0')}`;
    const link = document.createElement('a');
    link.href = entry.resultUrl;
    link.download = `closetmind-thu-do-${stamp}.png`;
    document.body.appendChild(link);
    link.click();
    link.remove();
    showToast('Đang tải ảnh mặc thử về máy.');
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

  const selectedIdSet = useMemo(() => new Set(selectedIds), [selectedIds]);

  return (
    <div className="mx-auto max-w-[1320px] px-5 py-7 sm:px-8 lg:px-10">
      {/* Chapter Header */}
      <div className="mb-6 flex flex-wrap items-end justify-between gap-4">
        <div>
          <p className="m-0 text-sm font-semibold uppercase tracking-[0.12em] text-terra-ink">
            Chương 03 · Thử đồ AI
          </p>
          <h1 className="mt-1 mb-0 font-serif text-3xl font-medium text-ink sm:text-4xl">
            Phòng thử đồ AI
          </h1>
          <p className="mt-1.5 mb-0 text-sm text-umber">
            Chọn người mẫu hoặc ảnh của bạn, rồi ghép tối đa {MAX_TRY_ON_ITEMS} món quần áo để xem
            trước khi mặc.
          </p>
        </div>
      </div>

      {/* Banners */}
      {wardrobeError && (
        <div
          role="alert"
          className="mb-5 flex items-center gap-2.5 rounded-2xl border border-danger/25 bg-danger-bg px-4 py-3 text-sm text-danger"
        >
          <AlertCircle className="h-4 w-4 shrink-0" aria-hidden="true" />
          <span>{wardrobeError}</span>
        </div>
      )}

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
            className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full text-danger hover:bg-danger/10 cursor-pointer"
          >
            <X className="h-4 w-4" aria-hidden="true" />
          </button>
        </div>
      )}

      {noticeMessage && (
        <div
          role="status"
          className="mb-5 flex items-center justify-between gap-3 rounded-2xl border border-terra/25 bg-terra-wash px-4 py-3 text-sm text-terra-ink"
        >
          <div className="flex items-center gap-2.5">
            <Info className="h-4 w-4 shrink-0" aria-hidden="true" />
            <span>{noticeMessage}</span>
          </div>
          <button
            type="button"
            onClick={() => setNoticeMessage(null)}
            aria-label="Đóng thông báo"
            className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full text-terra-ink hover:bg-terra/10 cursor-pointer"
          >
            <X className="h-4 w-4" aria-hidden="true" />
          </button>
        </div>
      )}

      {/* Loading / Empty Wardrobe State */}
      {!wardrobeLoaded ? (
        <div className="flex min-h-[360px] flex-col items-center justify-center rounded-3xl border border-sand bg-surface p-8 text-center">
          <Loader2 className="h-7 w-7 animate-spin text-terra-ink" aria-hidden="true" />
          <p className="m-0 mt-3 text-sm text-umber">Đang mở tủ đồ của bạn…</p>
        </div>
      ) : supportedGarments.length === 0 ? (
        <div className="mx-auto max-w-[540px] rounded-3xl border border-sand bg-surface p-8 text-center shadow-xs sm:p-10">
          <span className="mx-auto mb-4 flex h-14 w-14 items-center justify-center rounded-full border border-sand bg-stone text-umber">
            <Shirt className="h-7 w-7" aria-hidden="true" />
          </span>
          <h2 className="m-0 font-serif text-2xl text-ink">
            Tủ đồ chưa có quần áo để mặc thử
          </h2>
          <p className="mx-auto mt-2 mb-6 max-w-[42ch] text-sm leading-relaxed text-umber">
            Hãy thêm ít nhất một chiếc áo, quần, chân váy, váy liền hoặc áo khoác — hoặc nạp nhanh bộ tủ đồ mẫu ngay bên dưới.
          </p>
          <div className="flex flex-wrap items-center justify-center gap-3">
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
              Về trang Tủ đồ
            </Link>
          </div>
        </div>
      ) : (
        /* 2-Column Fitting Room Studio */
        <div className="grid grid-cols-1 items-start gap-8 lg:grid-cols-12 lg:gap-10">
          {/* Left Column: Mirror Stage */}
          <div className="lg:col-span-5">
            <TryOnMirrorStage
              personPreviewUrl={currentPersonPreviewUrl}
              personLabel={currentPersonLabel}
              selectedGarments={selectedGarments}
              activeEntry={activeEntry}
              history={history}
              runStage={runStage}
              onCancelRun={cancelOngoingRun}
              onSelectHistory={(entry) => {
                setActiveHistoryId(entry.id);
                setErrorMessage(null);
              }}
              onDownloadResult={handleDownloadResult}
              onCloseResult={() => setActiveHistoryId(null)}
            />
          </div>

          {/* Right Column: Person & Garment Controls */}
          <div className="space-y-6 lg:col-span-7">
            {/* Step 1: Person Selector */}
            <section
              aria-labelledby="tryon-person-heading"
              className="rounded-3xl border border-sand bg-surface p-5 shadow-sm sm:p-6"
            >
              <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
                <div>
                  <p className="m-0 text-xs font-semibold uppercase tracking-[0.12em] text-terra-ink">
                    Bước 1
                  </p>
                  <h2 id="tryon-person-heading" className="m-0 mt-0.5 font-serif text-xl text-ink">
                    Chọn người mặc thử
                  </h2>
                </div>

                <div
                  role="group"
                  aria-label="Chế độ ảnh người mẫu"
                  className="inline-flex rounded-full border border-sand bg-stone p-1"
                >
                  <button
                    type="button"
                    onClick={() => handleSelectMode('model')}
                    aria-pressed={personMode === 'model'}
                    className={`relative min-h-[40px] rounded-full px-3.5 text-xs font-medium transition-colors cursor-pointer active:scale-[0.97] ${
                      personMode === 'model'
                        ? 'text-alabaster'
                        : 'text-umber hover:text-ink'
                    }`}
                  >
                    {personMode === 'model' && (
                      <motion.span
                        layoutId="tryon-person-mode-pill"
                        transition={
                          prefersReduced
                            ? { duration: 0 }
                            : { type: 'spring', stiffness: 440, damping: 34 }
                        }
                        aria-hidden="true"
                        className="absolute inset-0 rounded-full bg-espresso"
                      />
                    )}
                    <span className="relative z-10">Người mẫu sẵn có</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => handleSelectMode('personal')}
                    aria-pressed={personMode === 'personal'}
                    className={`relative min-h-[40px] rounded-full px-3.5 text-xs font-medium transition-colors cursor-pointer active:scale-[0.97] ${
                      personMode === 'personal'
                        ? 'text-alabaster'
                        : 'text-umber hover:text-ink'
                    }`}
                  >
                    {personMode === 'personal' && (
                      <motion.span
                        layoutId="tryon-person-mode-pill"
                        transition={
                          prefersReduced
                            ? { duration: 0 }
                            : { type: 'spring', stiffness: 440, damping: 34 }
                        }
                        aria-hidden="true"
                        className="absolute inset-0 rounded-full bg-espresso"
                      />
                    )}
                    <span className="relative z-10">Ảnh của tôi</span>
                  </button>
                </div>
              </div>

              <AnimatePresence mode="wait" initial={false}>
              {personMode === 'model' ? (
                <motion.div
                  key="mode-model"
                  initial={prefersReduced ? false : { opacity: 0, y: 6 }}
                  animate={{ opacity: 1, y: 0 }}
                  exit={prefersReduced ? undefined : { opacity: 0, y: -4 }}
                  transition={{ duration: 0.18, ease: [0.23, 1, 0.32, 1] }}
                  className="grid grid-cols-2 gap-3"
                >
                  {TRY_ON_MODEL_PRESETS.map((preset) => {
                    const active = selectedModelId === preset.id;
                    return (
                      <motion.button
                        key={preset.id}
                        type="button"
                        whileTap={prefersReduced ? undefined : { scale: 0.97 }}
                        onClick={() => handleSelectPreset(preset.id)}
                        aria-pressed={active}
                        className={`flex min-h-[68px] items-center gap-3 rounded-2xl border p-2.5 text-left transition-colors cursor-pointer ${
                          active
                            ? 'border-espresso bg-stone/70 ring-1 ring-espresso'
                            : 'border-sand bg-alabaster hover:border-terra/50'
                        }`}
                      >
                        <img
                          src={preset.assetPath}
                          alt={preset.label}
                          className="h-14 w-11 shrink-0 rounded-xl border border-sand object-cover object-top"
                        />
                        <div className="min-w-0">
                          <p className="m-0 truncate text-sm font-medium text-ink">
                            {preset.label}
                          </p>
                          <p className="m-0 mt-0.5 truncate text-xs text-umber">
                            {preset.caption}
                          </p>
                        </div>
                      </motion.button>
                    );
                  })}
                </motion.div>
              ) : (
                <motion.div
                  key="mode-personal"
                  initial={prefersReduced ? false : { opacity: 0, y: 6 }}
                  animate={{ opacity: 1, y: 0 }}
                  exit={prefersReduced ? undefined : { opacity: 0, y: -4 }}
                  transition={{ duration: 0.18, ease: [0.23, 1, 0.32, 1] }}
                  className="space-y-3"
                >
                  <input
                    ref={fileInputRef}
                    id="tryon-personal-photo-input"
                    type="file"
                    accept="image/jpeg,image/png,image/webp"
                    onChange={(e) => void handlePickPersonalPhoto(e)}
                    className="sr-only"
                  />

                  {personalPhoto ? (
                    <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-sand bg-alabaster p-3">
                      <div className="flex min-w-0 items-center gap-3">
                        <img
                          src={personalPhoto.objectUrl}
                          alt="Ảnh cá nhân đã chọn"
                          className="h-16 w-14 shrink-0 rounded-xl border border-sand object-cover object-top"
                        />
                        <div className="min-w-0">
                          <p className="m-0 text-sm font-medium text-ink">
                            Đã chọn ảnh của bạn
                          </p>
                          <p className="m-0 mt-0.5 text-xs text-umber">
                            {personalConsented
                              ? 'Đã xác nhận quyền riêng tư cho tấm ảnh này'
                              : 'Sẽ hỏi xác nhận quyền riêng tư khi bấm mặc thử'}
                          </p>
                        </div>
                      </div>

                      <div className="flex items-center gap-2">
                        <button
                          type="button"
                          onClick={() => fileInputRef.current?.click()}
                          disabled={preparingPhoto}
                          className="btn-secondary !min-h-[44px] !px-3.5 text-xs"
                        >
                          Đổi ảnh khác
                        </button>
                        <button
                          type="button"
                          onClick={handleClearPersonalPhoto}
                          aria-label="Xóa ảnh cá nhân"
                          className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-surface text-umber transition-colors hover:bg-danger-bg hover:text-danger cursor-pointer"
                        >
                          <Trash2 className="h-4 w-4" aria-hidden="true" />
                        </button>
                      </div>
                    </div>
                  ) : (
                    <button
                      type="button"
                      onClick={() => fileInputRef.current?.click()}
                      disabled={preparingPhoto}
                      className="flex min-h-[96px] w-full flex-col items-center justify-center gap-2 rounded-2xl border-2 border-dashed border-sand bg-alabaster px-4 py-5 text-center transition-colors hover:border-terra-ink hover:bg-stone/50 cursor-pointer disabled:opacity-60"
                    >
                      {preparingPhoto ? (
                        <Loader2 className="h-5 w-5 animate-spin text-terra-ink" aria-hidden="true" />
                      ) : (
                        <UserRound className="h-5 w-5 text-terra-ink" aria-hidden="true" />
                      )}
                      <span className="text-sm font-medium text-ink">
                        {preparingPhoto ? 'Đang chuẩn bị ảnh…' : 'Chọn ảnh toàn thân từ máy'}
                      </span>
                      <span className="text-xs text-umber">
                        Ảnh chỉ giữ tạm trên trình duyệt, không tự tải lên đám mây
                      </span>
                    </button>
                  )}
                </motion.div>
              )}
              </AnimatePresence>
            </section>

            {/* Step 2: Outfit Picker */}
            <section
              aria-labelledby="tryon-garments-heading"
              className="rounded-3xl border border-sand bg-surface p-5 shadow-sm sm:p-6"
            >
              <div className="mb-3 flex flex-wrap items-baseline justify-between gap-2">
                <div>
                  <p className="m-0 text-xs font-semibold uppercase tracking-[0.12em] text-terra-ink">
                    Bước 2
                  </p>
                  <h2 id="tryon-garments-heading" className="m-0 mt-0.5 font-serif text-xl text-ink">
                    Chọn quần áo muốn mặc thử
                  </h2>
                </div>
                <span className="rounded-full border border-sand bg-stone px-3 py-1 text-xs font-semibold text-ink tabular-nums">
                  {selectedGarments.length}/{MAX_TRY_ON_ITEMS} món
                </span>
              </div>

              <p className="m-0 mb-4 text-xs text-umber">
                Hiện hỗ trợ 5 nhóm quần áo (Áo, Quần, Chân váy, Váy liền, Áo khoác). Giày và phụ
                kiện sẽ mở rộng sau.
              </p>

              {/* Selected Items Strip */}
              <AnimatePresence initial={false}>
              {selectedGarments.length > 0 && (
                <motion.div
                  initial={prefersReduced ? false : { opacity: 0, height: 0 }}
                  animate={{ opacity: 1, height: 'auto' }}
                  exit={prefersReduced ? undefined : { opacity: 0, height: 0 }}
                  transition={{ duration: 0.2, ease: [0.23, 1, 0.32, 1] }}
                  className="overflow-hidden"
                >
                <div className="mb-4 flex flex-wrap items-center gap-2 rounded-2xl border border-sand bg-alabaster p-2.5">
                  <AnimatePresence initial={false}>
                  {selectedGarments.map((item) => {
                    const imgUrl = resolveGarmentImageUrl(item);
                    return (
                      <motion.button
                        key={item.id}
                        type="button"
                        layout={!prefersReduced}
                        initial={prefersReduced ? false : { opacity: 0, scale: 0.9 }}
                        animate={{ opacity: 1, scale: 1 }}
                        exit={prefersReduced ? undefined : { opacity: 0, scale: 0.9 }}
                        transition={{ duration: 0.16, ease: [0.23, 1, 0.32, 1] }}
                        onClick={() => handleToggleGarment(item)}
                        aria-label={`Bỏ chọn ${item.name}`}
                        className="inline-flex min-h-[44px] items-center gap-2 rounded-full border border-sand bg-surface pl-1.5 pr-3 text-xs font-medium text-ink transition-colors hover:border-terra/50 hover:bg-stone cursor-pointer"
                      >
                        {imgUrl ? (
                          <img
                            src={imgUrl}
                            alt=""
                            className="h-8 w-8 rounded-full border border-sand object-cover"
                          />
                        ) : (
                          <span className="flex h-8 w-8 items-center justify-center rounded-full bg-stone text-umber">
                            <Shirt className="h-3.5 w-3.5" aria-hidden="true" />
                          </span>
                        )}
                        <span className="max-w-[140px] truncate">{item.name}</span>
                        <X className="h-3.5 w-3.5 text-umber" aria-hidden="true" />
                      </motion.button>
                    );
                  })}
                  </AnimatePresence>

                  {selectedGarments.length > 1 && (
                    <button
                      type="button"
                      onClick={handleClearSelection}
                      className="btn-ghost !min-h-[44px] !px-3 text-xs"
                    >
                      Bỏ chọn hết
                    </button>
                  )}
                </div>
                </motion.div>
              )}
              </AnimatePresence>

              {/* Category Filter Tabs */}
              <div
                role="tablist"
                aria-label="Lọc nhóm quần áo thử đồ"
                className="no-scrollbar mb-4 flex gap-1.5 overflow-x-auto pb-1"
              >
                {TRY_ON_FILTER_CATEGORIES.map((cat) => {
                  const active = categoryFilter === cat;
                  const count = categoryCounts[cat] ?? 0;
                  if (cat !== ALL_CATEGORY && count === 0) return null;
                  return (
                    <button
                      key={cat}
                      type="button"
                      role="tab"
                      aria-selected={active}
                      onClick={() => setCategoryFilter(cat)}
                      className={`relative inline-flex min-h-[44px] shrink-0 items-center gap-1.5 rounded-full border px-3.5 text-xs font-medium transition-colors cursor-pointer active:scale-[0.97] ${
                        active
                          ? 'border-espresso text-alabaster'
                          : 'border-sand bg-alabaster text-umber hover:bg-stone hover:text-ink'
                      }`}
                    >
                      {active && (
                        <motion.span
                          layoutId="tryon-cat-pill"
                          transition={
                            prefersReduced
                              ? { duration: 0 }
                              : { type: 'spring', stiffness: 440, damping: 34 }
                          }
                          aria-hidden="true"
                          className="absolute inset-0 rounded-full bg-espresso"
                        />
                      )}
                      <span className="relative z-10">{categoryLabel(cat)}</span>
                      <span
                        className={`relative z-10 text-xs font-semibold tabular-nums ${
                          active ? 'text-alabaster/90' : 'text-umber'
                        }`}
                      >
                        {count}
                      </span>
                    </button>
                  );
                })}
              </div>

              {/* Garment Grid */}
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:max-h-[380px] lg:overflow-y-auto lg:pr-1">
                {filteredGarments.map((item) => {
                  const selected = selectedIdSet.has(item.id);
                  const imgUrl = resolveGarmentImageUrl(item);
                  return (
                    <motion.button
                      key={item.id}
                      type="button"
                      whileTap={prefersReduced ? undefined : { scale: 0.97 }}
                      onClick={() => handleToggleGarment(item)}
                      aria-pressed={selected}
                      className={`group flex flex-col overflow-hidden rounded-2xl border bg-surface text-left shadow-2xs transition-colors cursor-pointer ${
                        selected
                          ? 'border-espresso ring-1 ring-espresso'
                          : 'border-sand hover:border-terra-ink'
                      }`}
                    >
                      <div className="relative aspect-[3/4] w-full overflow-hidden bg-stone">
                        {imgUrl ? (
                          <img
                            src={imgUrl}
                            alt={item.name}
                            className="h-full w-full object-cover"
                          />
                        ) : (
                          <div className="flex h-full w-full items-center justify-center text-umber">
                            <Shirt className="h-8 w-8" aria-hidden="true" />
                          </div>
                        )}

                        {selected && (
                          <span className="absolute right-2 top-2 flex h-7 w-7 items-center justify-center rounded-full bg-espresso text-alabaster shadow-xs">
                            <Check className="h-4 w-4" aria-hidden="true" />
                          </span>
                        )}
                      </div>

                      <div className="p-2.5">
                        <p className="m-0 line-clamp-1 text-sm font-medium text-ink">
                          {item.name}
                        </p>
                        <p className="m-0 mt-0.5 text-xs text-umber">
                          {categoryLabel(item.category)}
                        </p>
                      </div>
                    </motion.button>
                  );
                })}
              </div>

              {/* Single Primary CTA */}
              <div className="mt-5 border-t border-sand pt-5">
                <Magnetic className="w-full">
                  <ShimmerCta
                    onClick={handlePrimaryTryOnClick}
                    disabled={!canTriggerTryOn}
                    className="w-full !min-h-[48px] text-sm"
                  >
                    <Sparkles className="h-4 w-4" aria-hidden="true" />
                    <span>
                      {selectedGarments.length > 0
                        ? `Mặc thử AI (${selectedGarments.length} món)`
                        : 'Chọn ít nhất 1 món để mặc thử AI'}
                    </span>
                  </ShimmerCta>
                </Magnetic>
              </div>
            </section>
          </div>
        </div>
      )}

      {/* Personal Photo Privacy Consent Dialog */}
      <TryOnConsentDialog
        open={consentDialogOpen}
        photoPreviewUrl={personalPhoto?.objectUrl ?? null}
        onCancel={() => setConsentDialogOpen(false)}
        onConfirm={handleConfirmConsent}
      />

      {/* Status Toast */}
      <AnimatePresence>
        {statusToast && (
          <motion.div
            role="status"
            initial={prefersReduced ? { opacity: 0 } : { opacity: 0, y: 12 }}
            animate={prefersReduced ? { opacity: 1 } : { opacity: 1, y: 0 }}
            exit={prefersReduced ? { opacity: 0 } : { opacity: 0, y: 8 }}
            transition={prefersReduced ? { duration: 0 } : { duration: 0.2 }}
            className="fixed bottom-24 left-1/2 z-50 flex max-w-[calc(100vw-2rem)] -translate-x-1/2 items-center gap-2 rounded-full border border-sand bg-espresso px-4 py-2.5 text-sm font-medium text-alabaster shadow-lg md:bottom-6"
          >
            <ImagePlus className="h-4 w-4 text-sage-mist" aria-hidden="true" />
            <span>{statusToast}</span>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}
