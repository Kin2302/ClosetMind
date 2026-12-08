import { useEffect, useRef, useState, type ChangeEvent } from 'react';
import { motion } from 'motion/react';
import { Loader2, ShieldCheck, Sparkles, Upload, X } from 'lucide-react';
import { AtelierModalBackdrop, ShimmerCta } from '../motion/AtelierMotion';
import {
  buildRoomTryOnCacheKey,
  cleanCloudinaryImageUrl,
  isOwnedRoomTryOnPublicId,
  MAX_TRY_ON_CACHE,
  snapshotToTempGarment,
  type FittingRoom,
  type RoomOutfitLook,
  type RoomTryOnResult,
} from '../../data/fittingRoomModels';
import {
  applyTryOnSlotSelection,
  isTryOnClothingSupported,
  TRY_ON_MODEL_PRESETS,
  type TryOnHistoryEntry,
  type TryOnModelPresetId,
  type TryOnPersonMode,
} from '../../data/tryOnModels';
import { uploadTryOnResultToCloudinary } from '../../lib/garmentMediaService';
import { prepareGarmentImage } from '../../lib/imagePrepare';
import {
  loadPresetPersonBlob,
  runPreviewTryOnMock,
  runTryOnRequest,
} from '../../lib/tryOnService';
import { TryOnMirrorStage, type TryOnRunStage } from './TryOnMirrorStage';

interface PersonalPhotoState {
  blob: Blob;
  filename: string;
  previewUrl: string;
  signature: string;
}

export function RoomTryOnModal({
  open,
  room,
  look,
  currentUserUid,
  isPreview,
  onPublishResult,
  onClose,
}: {
  open: boolean;
  room: FittingRoom;
  look: RoomOutfitLook | null;
  currentUserUid: string;
  isPreview: boolean;
  onPublishResult: (params: {
    lookId: string;
    preview: RoomTryOnResult;
    nextCache: RoomTryOnResult[];
    evictedPublicIds: string[];
  }) => Promise<void>;
  onClose: () => void;
}) {
  const [personMode, setPersonMode] = useState<TryOnPersonMode>('model');
  const [selectedModelId, setSelectedModelId] = useState<TryOnModelPresetId>('female');
  const [personalPhoto, setPersonalPhoto] = useState<PersonalPhotoState | null>(null);
  const [consentAiTemp, setConsentAiTemp] = useState(false);
  const [consentShareToRoom, setConsentShareToRoom] = useState(false);
  const [consentDialogOpen, setConsentDialogOpen] = useState(false);

  const [runStage, setRunStage] = useState<TryOnRunStage>('idle');
  const [error, setError] = useState<string | null>(null);
  const [activeEntry, setActiveEntry] = useState<TryOnHistoryEntry | null>(null);
  const [activeBlob, setActiveBlob] = useState<Blob | null>(null);
  const [fromRoomCache, setFromRoomCache] = useState<RoomTryOnResult | null>(null);
  const [publishing, setPublishing] = useState(false);

  const abortRef = useRef<AbortController | null>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const objectUrlsRef = useRef<string[]>([]);

  const registerBlobUrl = (blob: Blob): string => {
    const url = URL.createObjectURL(blob);
    objectUrlsRef.current.push(url);
    return url;
  };

  useEffect(() => {
    return () => {
      abortRef.current?.abort();
      for (const url of objectUrlsRef.current) {
        URL.revokeObjectURL(url);
      }
      objectUrlsRef.current = [];
    };
  }, []);

  useEffect(() => {
    if (!open) {
      abortRef.current?.abort();
      setRunStage('idle');
      setError(null);
      setConsentDialogOpen(false);
      setConsentShareToRoom(false);
      return;
    }
    setActiveEntry(null);
    setActiveBlob(null);
    setFromRoomCache(null);
    setConsentShareToRoom(false);
    setError(null);
  }, [open, look?.id]);

  if (!open || !look) return null;

  // Map look items into supported clothing garments (max 4, no slot conflict)
  const unsupportedCount = look.items.filter((i) => !isTryOnClothingSupported(i)).length;
  let tryOnGarments: ReturnType<typeof snapshotToTempGarment>[] = [];
  const entryIdByGarmentId = new Map<string, string>();
  for (const snap of look.items) {
    if (!isTryOnClothingSupported(snap)) continue;
    const temp = snapshotToTempGarment(snap);
    entryIdByGarmentId.set(temp.id, snap.entryId);
    tryOnGarments = applyTryOnSlotSelection(tryOnGarments, temp);
  }
  const selectedEntryIds = tryOnGarments.map((g) => entryIdByGarmentId.get(g.id) ?? g.id);

  const selectedModel =
    TRY_ON_MODEL_PRESETS.find((m) => m.id === selectedModelId) ?? TRY_ON_MODEL_PRESETS[0];
  const personPreviewUrl =
    personMode === 'model' ? selectedModel.assetPath : (personalPhoto?.previewUrl ?? null);
  const personLabel =
    personMode === 'model' ? selectedModel.label : 'Ảnh cá nhân của bạn';

  const personKey =
    personMode === 'model'
      ? `model:${selectedModel.id}`
      : `personal:${currentUserUid}:${personalPhoto?.signature ?? 'none'}`;
  const cacheKey = buildRoomTryOnCacheKey(personKey, selectedEntryIds);

  const handlePersonalFile = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    setError(null);

    try {
      const prepared = await prepareGarmentImage(file);
      if (personalPhoto?.previewUrl) {
        URL.revokeObjectURL(personalPhoto.previewUrl);
        objectUrlsRef.current = objectUrlsRef.current.filter(
          (url) => url !== personalPhoto.previewUrl,
        );
      }
      const previewUrl = registerBlobUrl(prepared.blob);
      setPersonalPhoto({
        blob: prepared.blob,
        filename: prepared.filename,
        previewUrl,
        signature: `${file.size}:${file.lastModified}`,
      });
      setPersonMode('personal');
      // Reset both privacy consents whenever user changes personal photo
      setConsentAiTemp(false);
      setConsentShareToRoom(false);
      setActiveEntry(null);
      setActiveBlob(null);
      setFromRoomCache(null);
    } catch (err) {
      setError(
        err instanceof Error
          ? err.message
          : 'Không thể đọc ảnh cá nhân. Vui lòng chọn ảnh JPEG, PNG hoặc WebP.',
      );
    }
  };

  const executeTryOn = async () => {
    if (tryOnGarments.length === 0) {
      setError('Bộ phối này chưa có món quần áo hợp lệ (Áo, Quần, Váy) để thử AI.');
      return;
    }
    if (personMode === 'personal' && !personalPhoto) {
      setError('Vui lòng chọn ảnh cá nhân trước khi thử đồ.');
      return;
    }

    // Check room cache first
    const cached = room.tryOnCache.find((c) => c.cacheKey === cacheKey);
    if (cached) {
      setError(null);
      setFromRoomCache(cached);
      setActiveBlob(null);
      setActiveEntry({
        id: `cached_${Date.now()}`,
        cacheKey,
        personLabel,
        personMode,
        modelId: personMode === 'model' ? selectedModel.id : null,
        garmentIds: tryOnGarments.map((g) => g.id),
        garmentNames: tryOnGarments.map((g) => g.name),
        beforeUrl: personPreviewUrl ?? selectedModel.assetPath,
        resultUrl: cached.resultImageUrl,
        beforeIsBlob: false,
        resultIsBlob: false,
        createdAt: Date.now(),
      });
      return;
    }

    abortRef.current?.abort();
    const controller = new AbortController();
    abortRef.current = controller;
    setError(null);
    setFromRoomCache(null);
    setRunStage('preparing');

    try {
      const personPayload =
        personMode === 'model'
          ? await loadPresetPersonBlob(selectedModel, controller.signal)
          : { blob: personalPhoto!.blob, filename: personalPhoto!.filename };

      const payload = isPreview
        ? await runPreviewTryOnMock({
            signal: controller.signal,
            onStage: (s) => setRunStage(s),
          })
        : await runTryOnRequest({
            personBlob: personPayload.blob,
            personFilename: personPayload.filename,
            garments: tryOnGarments,
            signal: controller.signal,
            onStage: (s) => setRunStage(s),
          });

      if (controller.signal.aborted) return;

      const beforeUrl =
        personMode === 'model' ? selectedModel.assetPath : personalPhoto!.previewUrl;
      const resultUrl = registerBlobUrl(payload.blob);

      setActiveBlob(payload.blob);
      setActiveEntry({
        id: `room_tryon_${Date.now()}`,
        cacheKey,
        personLabel,
        personMode,
        modelId: personMode === 'model' ? selectedModel.id : null,
        garmentIds: tryOnGarments.map((g) => g.id),
        garmentNames: tryOnGarments.map((g) => g.name),
        beforeUrl,
        resultUrl,
        beforeIsBlob: false,
        resultIsBlob: true,
        createdAt: Date.now(),
      });
      setRunStage('idle');
    } catch (err) {
      if (err instanceof DOMException && err.name === 'AbortError') {
        setRunStage('idle');
        return;
      }
      setRunStage('idle');
      setError(
        err instanceof Error ? err.message : 'Không thể thử đồ AI lúc này. Vui lòng thử lại.',
      );
    }
  };

  const handleStartTryOn = () => {
    setError(null);
    if (personMode === 'personal') {
      if (!personalPhoto) {
        setError('Hãy chọn ảnh của bạn trước khi mặc thử.');
        return;
      }
      if (!consentAiTemp || !consentShareToRoom) {
        setConsentDialogOpen(true);
        return;
      }
    }
    void executeTryOn();
  };

  const handlePublish = async () => {
    if (!activeEntry || publishing) return;
    setPublishing(true);
    setError(null);

    try {
      const joinedIds = [...selectedEntryIds].sort().join(',').slice(0, 290) || look.id;
      const joinedNames = tryOnGarments.map((g) => g.name).join(' + ');
      const safeNames =
        joinedNames.length > 150 ? `${joinedNames.slice(0, 147)}...` : joinedNames || look.title;

      let resultImageUrl = activeEntry.resultUrl;
      let resultPublicId: string | null = null;

      if (fromRoomCache) {
        resultImageUrl = fromRoomCache.resultImageUrl;
        // Never reference another user's Cloudinary publicId for deletion
        resultPublicId =
          fromRoomCache.createdByUid === currentUserUid ? fromRoomCache.resultPublicId : null;
      } else if (isPreview) {
        resultImageUrl = '/assets/studio/after.png';
      } else if (activeBlob) {
        const ext = activeBlob.type.includes('png')
          ? 'png'
          : activeBlob.type.includes('webp')
            ? 'webp'
            : 'jpg';
        const uploaded = await uploadTryOnResultToCloudinary(
          activeBlob,
          `room_tryon.${ext}`,
        );
        resultImageUrl = uploaded.secureUrl;
        resultPublicId = uploaded.publicId;
      }

      const roomResult: RoomTryOnResult = {
        cacheKey,
        garmentEntryId: joinedIds,
        garmentName: safeNames,
        personMode: personMode === 'personal' ? 'personalPhoto' : 'standardModel',
        modelPresetId: personMode === 'model' ? selectedModel.id : null,
        resultImageUrl,
        resultPublicId,
        createdByUid: currentUserUid,
        createdAt: new Date(),
      };

      const filtered = room.tryOnCache.filter((e) => e.cacheKey !== cacheKey);
      const nextAll = [roomResult, ...filtered];
      const kept = nextAll.slice(0, MAX_TRY_ON_CACHE);
      const evictedPublicIds = nextAll
        .slice(MAX_TRY_ON_CACHE)
        .filter((e) => e.createdByUid === currentUserUid && isOwnedRoomTryOnPublicId(e.resultPublicId, currentUserUid))
        .map((e) => e.resultPublicId!);

      await onPublishResult({
        lookId: look.id,
        preview: roomResult,
        nextCache: kept,
        evictedPublicIds,
      });
      onClose();
    } catch (err) {
      setError(
        err instanceof Error
          ? err.message
          : 'Không thể chiếu ảnh AI lên khung lúc này. Vui lòng thử lại.',
      );
    } finally {
      setPublishing(false);
    }
  };

  const handleDownload = async (entry: TryOnHistoryEntry) => {
    if (entry.resultUrl.startsWith('blob:')) {
      const a = document.createElement('a');
      a.href = entry.resultUrl;
      a.download = `closetmind-${look.id}.png`;
      a.click();
      return;
    }

    const safeUrl = cleanCloudinaryImageUrl(entry.resultUrl);
    if (!safeUrl) {
      setError('Đường dẫn ảnh tải về không hợp lệ.');
      return;
    }

    try {
      const res = await fetch(safeUrl);
      if (!res.ok) throw new Error('download_failed');
      const blob = await res.blob();
      if (!/^image\/(png|jpeg|webp)$/i.test(blob.type)) {
        throw new Error('invalid_mime');
      }
      const objectUrl = URL.createObjectURL(blob);
      const ext = blob.type.includes('webp')
        ? 'webp'
        : blob.type.includes('jpeg')
          ? 'jpg'
          : 'png';
      const a = document.createElement('a');
      a.href = objectUrl;
      a.download = `closetmind-${look.id}.${ext}`;
      a.click();
      window.setTimeout(() => URL.revokeObjectURL(objectUrl), 10_000);
    } catch {
      setError('Không thể tải ảnh về máy lúc này. Vui lòng thử lại.');
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center p-3 sm:p-5"
      role="dialog"
      aria-modal="true"
      aria-labelledby="room-tryon-modal-title"
    >
      <div
        onClick={() => {
          if (runStage === 'idle' && !publishing) onClose();
        }}
        className="fixed inset-0 bg-ink/45 backdrop-blur-[2px]"
        aria-hidden="true"
      />

      <motion.div
        initial={{ opacity: 0, scale: 0.96, y: 10 }}
        animate={{ opacity: 1, scale: 1, y: 0 }}
        transition={{ duration: 0.22, ease: [0.23, 1, 0.32, 1] }}
        className="relative z-10 flex max-h-[92vh] w-full max-w-[960px] flex-col overflow-hidden rounded-3xl border border-sand bg-alabaster text-ink shadow-2xl"
      >
        <div className="flex items-center justify-between gap-3 border-b border-sand bg-surface px-5 py-3.5">
          <div>
            <p className="m-0 text-xs font-medium uppercase tracking-[0.14em] text-terra-ink">
              Phòng thay đồ chung · {room.roomCode}
            </p>
            <h2 id="room-tryon-modal-title" className="m-0 font-serif text-xl text-ink">
              Mặc thử AI cho {look.title}
            </h2>
          </div>

          <button
            type="button"
            disabled={publishing}
            onClick={() => {
              abortRef.current?.abort();
              onClose();
            }}
            aria-label="Đóng gương thử đồ phòng chung"
            className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-alabaster text-ink hover:bg-stone cursor-pointer"
          >
            <X className="h-5 w-5" aria-hidden="true" />
          </button>
        </div>

        <div className="grid flex-1 gap-6 overflow-y-auto p-5 lg:grid-cols-[minmax(0,1fr)_340px]">
          <TryOnMirrorStage
            personPreviewUrl={personPreviewUrl}
            personLabel={personLabel}
            selectedGarments={tryOnGarments}
            activeEntry={activeEntry}
            history={[]}
            runStage={runStage}
            onCancelRun={() => {
              abortRef.current?.abort();
              setRunStage('idle');
            }}
            onSelectHistory={() => {}}
            onDownloadResult={handleDownload}
            onCloseResult={() => {
              setActiveEntry(null);
              setActiveBlob(null);
              setFromRoomCache(null);
            }}
          />

          <div className="space-y-4">
            {error && (
              <div
                role="alert"
                className="rounded-2xl border border-danger/25 bg-danger-bg p-3.5 text-sm text-danger"
              >
                {error}
              </div>
            )}

            {unsupportedCount > 0 && (
              <div className="rounded-2xl border border-sand bg-stone p-3 text-xs text-umber">
                Lưu ý: {unsupportedCount} món Giày/Phụ kiện trên khung sẽ được bỏ qua khi thử đồ AI.
              </div>
            )}

            <section className="rounded-2xl border border-sand bg-surface p-4 space-y-3">
              <h3 className="m-0 font-serif text-base text-ink">1. Chọn người mặc thử</h3>

              <div className="grid grid-cols-2 gap-2">
                <button
                  type="button"
                  onClick={() => {
                    setPersonMode('model');
                    setError(null);
                  }}
                  className={`relative min-h-[44px] rounded-xl border px-3 text-xs font-medium transition-colors cursor-pointer active:scale-[0.97] ${
                    personMode === 'model'
                      ? 'border-espresso text-alabaster'
                      : 'border-sand bg-alabaster text-ink hover:bg-stone'
                  }`}
                >
                  {personMode === 'model' && (
                    <motion.span
                      layoutId="room-tryon-person-pill"
                      transition={{ type: 'spring', stiffness: 440, damping: 34 }}
                      aria-hidden="true"
                      className="absolute inset-0 rounded-xl bg-espresso"
                    />
                  )}
                  <span className="relative z-10">Mẫu chuẩn studio</span>
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setPersonMode('personal');
                    setError(null);
                  }}
                  className={`relative min-h-[44px] rounded-xl border px-3 text-xs font-medium transition-colors cursor-pointer active:scale-[0.97] ${
                    personMode === 'personal'
                      ? 'border-espresso text-alabaster'
                      : 'border-sand bg-alabaster text-ink hover:bg-stone'
                  }`}
                >
                  {personMode === 'personal' && (
                    <motion.span
                      layoutId="room-tryon-person-pill"
                      transition={{ type: 'spring', stiffness: 440, damping: 34 }}
                      aria-hidden="true"
                      className="absolute inset-0 rounded-xl bg-espresso"
                    />
                  )}
                  <span className="relative z-10">Ảnh của tôi</span>
                </button>
              </div>

              {personMode === 'model' ? (
                <div className="grid grid-cols-2 gap-2">
                  {TRY_ON_MODEL_PRESETS.map((preset) => {
                    const active = selectedModelId === preset.id;
                    return (
                      <button
                        key={preset.id}
                        type="button"
                        onClick={() => {
                          setSelectedModelId(preset.id);
                          setActiveEntry(null);
                          setFromRoomCache(null);
                        }}
                        className={`flex items-center gap-2.5 rounded-2xl border p-2 text-left cursor-pointer ${
                          active
                            ? 'border-espresso bg-stone'
                            : 'border-sand bg-alabaster hover:border-terra/50'
                        }`}
                      >
                        <img
                          src={preset.assetPath}
                          alt={preset.label}
                          className="h-12 w-10 shrink-0 rounded-lg object-cover object-top"
                        />
                        <span className="text-xs font-medium text-ink">{preset.label}</span>
                      </button>
                    );
                  })}
                </div>
              ) : (
                <div className="space-y-2.5">
                  <input
                    ref={fileInputRef}
                    type="file"
                    accept="image/jpeg,image/png,image/webp"
                    onChange={handlePersonalFile}
                    className="hidden"
                  />
                  <button
                    type="button"
                    onClick={() => fileInputRef.current?.click()}
                    className="btn-secondary w-full text-xs"
                  >
                    <Upload className="h-4 w-4" aria-hidden="true" />
                    <span>{personalPhoto ? 'Đổi ảnh cá nhân khác' : 'Chọn ảnh toàn thân'}</span>
                  </button>
                  <p className="m-0 text-xs leading-relaxed text-umber">
                    Ảnh gốc chỉ giữ tạm trên máy. Khi bấm thử đồ sẽ hỏi xác nhận gửi tạm AI &amp;
                    chiếu lên phòng chung.
                  </p>
                </div>
              )}
            </section>

            <section className="rounded-2xl border border-sand bg-surface p-4 space-y-3">
              <div className="flex items-center justify-between gap-2">
                <h3 className="m-0 font-serif text-base text-ink">2. Quần áo sẽ mặc thử</h3>
                <span className="text-xs text-umber tabular-nums">{tryOnGarments.length}/4 món</span>
              </div>

              {tryOnGarments.length === 0 ? (
                <p className="m-0 text-xs text-umber">
                  Chưa có Áo, Quần, Chân váy hay Váy liền nào trong khung này.
                </p>
              ) : (
                <div className="flex flex-wrap gap-1.5">
                  {tryOnGarments.map((g) => (
                    <span
                      key={g.id}
                      className="rounded-full border border-sand bg-alabaster px-3 py-1 text-xs font-medium text-ink"
                    >
                      {g.name}
                    </span>
                  ))}
                </div>
              )}

              <ShimmerCta
                disabled={runStage !== 'idle' || publishing || tryOnGarments.length === 0}
                onClick={handleStartTryOn}
                className="w-full"
              >
                {runStage !== 'idle' ? (
                  <Loader2 className="h-4 w-4 animate-spin text-brass" aria-hidden="true" />
                ) : (
                  <Sparkles className="h-4 w-4 text-terra" aria-hidden="true" />
                )}
                <span>
                  {runStage !== 'idle'
                    ? 'Đang xử lý mặc thử…'
                    : activeEntry
                      ? 'Thử lại lượt mới'
                      : `Mặc thử AI (${tryOnGarments.length} món)`}
                </span>
              </ShimmerCta>

              {activeEntry && runStage === 'idle' && (
                <div className="space-y-2 border-t border-sand pt-3">
                  {fromRoomCache && (
                    <p className="m-0 text-xs font-medium text-sage">
                      Lấy ngay từ bộ nhớ đệm của phòng (0 tốn lượt AI).
                    </p>
                  )}
                  <button
                    type="button"
                    disabled={publishing}
                    onClick={() => void handlePublish()}
                    className="inline-flex min-h-[44px] w-full items-center justify-center gap-2 rounded-full bg-terra-ink px-5 text-sm font-semibold text-alabaster transition-colors hover:bg-espresso disabled:opacity-55 cursor-pointer"
                  >
                    <Sparkles className="h-4 w-4" aria-hidden="true" />
                    <span>
                      {publishing ? 'Đang chiếu lên phòng…' : `Chiếu lên ${look.title}`}
                    </span>
                  </button>
                </div>
              )}
            </section>
          </div>
        </div>
      </motion.div>

      {/* 2-Step Privacy Consent Dialog for Personal Photo in Shared Room */}
      <AtelierModalBackdrop
        open={consentDialogOpen}
        onClose={() => setConsentDialogOpen(false)}
        zIndexClass="z-60"
        ariaLabel="Xác nhận 2 bước với ảnh cá nhân"
        panelClassName="relative z-10 w-full max-w-[460px] rounded-3xl border border-sand bg-alabaster p-6 text-ink shadow-2xl"
      >
            <div className="mb-4 flex items-center gap-2.5">
              <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full border border-sage/25 bg-sage-mist text-sage">
                <ShieldCheck className="h-5 w-5" aria-hidden="true" />
              </span>
              <div>
                <p className="m-0 text-xs font-medium uppercase tracking-[0.14em] text-terra-ink">
                  Riêng tư phòng chung
                </p>
                <h3 id="room-tryon-consent-title" className="m-0 font-serif text-xl text-ink">
                  Xác nhận 2 bước với ảnh cá nhân
                </h3>
              </div>
            </div>

            <div className="space-y-3">
              <label className="flex cursor-pointer items-start gap-3 rounded-2xl border border-sand bg-surface p-3.5 text-sm">
                <input
                  type="checkbox"
                  checked={consentAiTemp}
                  onChange={(e) => setConsentAiTemp(e.target.checked)}
                  className="mt-0.5 h-5 w-5 shrink-0 accent-espresso"
                />
                <span>
                  Đồng ý gửi tạm ảnh cá nhân lên máy chủ thử đồ AI (FASHN VTON trên Modal hoặc nhà
                  cung cấp dự phòng fal.ai / Hugging Face), không lưu ảnh gốc lên tài khoản đám mây.
                </span>
              </label>

              <label className="flex cursor-pointer items-start gap-3 rounded-2xl border border-sand bg-surface p-3.5 text-sm">
                <input
                  type="checkbox"
                  checked={consentShareToRoom}
                  onChange={(e) => setConsentShareToRoom(e.target.checked)}
                  className="mt-0.5 h-5 w-5 shrink-0 accent-espresso"
                />
                <span>
                  Đồng ý chiếu ảnh kết quả mặc thử lên khung {look.title} (ảnh kết quả được lưu tạm
                  trên Cloudinary để bạn bè trong phòng xem &amp; có thể gỡ bất cứ lúc nào).
                </span>
              </label>
            </div>

            <div className="mt-5 flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
              <button
                type="button"
                onClick={() => setConsentDialogOpen(false)}
                className="btn-secondary"
              >
                Hủy
              </button>
              <button
                type="button"
                disabled={!consentAiTemp || !consentShareToRoom}
                onClick={() => {
                  setConsentDialogOpen(false);
                  void executeTryOn();
                }}
                className="btn-primary"
              >
                Đồng ý &amp; thử ngay
              </button>
            </div>
      </AtelierModalBackdrop>
    </div>
  );
}
