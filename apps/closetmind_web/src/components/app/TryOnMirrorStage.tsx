import {
  useEffect,
  useRef,
  useState,
  type KeyboardEvent,
  type PointerEvent,
} from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { AtelierScanBeam } from '../motion/AtelierMotion';
import {
  ChevronsLeftRight,
  Download,
  ImagePlus,
  RotateCcw,
  Shirt,
  Sparkles,
} from 'lucide-react';
import type { GarmentItem } from '../../data/sampleGarments';
import {
  MAX_SESSION_TRY_ON_HISTORY,
  type TryOnHistoryEntry,
} from '../../data/tryOnModels';
import { resolveGarmentImageUrl } from '../../data/wardrobeRepo';

export type TryOnRunStage = 'idle' | 'preparing' | 'processing';

export function TryOnMirrorStage({
  personPreviewUrl,
  personLabel,
  selectedGarments,
  activeEntry,
  history,
  runStage,
  onCancelRun,
  onSelectHistory,
  onDownloadResult,
  onCloseResult,
}: {
  personPreviewUrl: string | null;
  personLabel: string;
  selectedGarments: readonly GarmentItem[];
  activeEntry: TryOnHistoryEntry | null;
  history: readonly TryOnHistoryEntry[];
  runStage: TryOnRunStage;
  onCancelRun: () => void;
  onSelectHistory: (entry: TryOnHistoryEntry) => void;
  onDownloadResult: (entry: TryOnHistoryEntry) => void;
  onCloseResult: () => void;
}) {
  const prefersReduced = useReducedMotion();
  const isRunning = runStage !== 'idle';

  const [elapsedSeconds, setElapsedSeconds] = useState(0);
  useEffect(() => {
    if (!isRunning) {
      setElapsedSeconds(0);
      return;
    }
    const start = Date.now();
    const timer = window.setInterval(() => {
      setElapsedSeconds(Math.max(1, Math.floor((Date.now() - start) / 1000)));
    }, 1000);
    return () => window.clearInterval(timer);
  }, [isRunning]);

  // 1:1 pointer tracking for Before/After comparison slider (zero React re-renders during drag)
  const sliderRef = useRef<HTMLDivElement>(null);
  const beforeImgRef = useRef<HTMLImageElement>(null);
  const dividerRef = useRef<HTMLDivElement>(null);
  const posRef = useRef(52);
  const activePointerIdRef = useRef<number | null>(null);
  const [announcedPos, setAnnouncedPos] = useState(52);

  const applySliderPosition = (rawPct: number) => {
    const pct = Math.max(0, Math.min(100, rawPct));
    posRef.current = pct;
    if (beforeImgRef.current) {
      beforeImgRef.current.style.clipPath = `inset(0 ${100 - pct}% 0 0)`;
    }
    if (dividerRef.current) {
      dividerRef.current.style.left = `${pct}%`;
    }
    if (sliderRef.current) {
      sliderRef.current.setAttribute('aria-valuenow', String(Math.round(pct)));
    }
  };

  useEffect(() => {
    if (!activeEntry) return;
    applySliderPosition(52);
    setAnnouncedPos(52);
  }, [activeEntry?.id]);

  const updateFromClientX = (clientX: number) => {
    const rect = sliderRef.current?.getBoundingClientRect();
    if (!rect || rect.width <= 0) return;
    const pct = ((clientX - rect.left) / rect.width) * 100;
    applySliderPosition(pct);
  };

  const handlePointerDown = (e: PointerEvent<HTMLDivElement>) => {
    if (activePointerIdRef.current !== null) return;
    activePointerIdRef.current = e.pointerId;
    e.currentTarget.setPointerCapture(e.pointerId);
    updateFromClientX(e.clientX);
  };

  const handlePointerMove = (e: PointerEvent<HTMLDivElement>) => {
    if (activePointerIdRef.current !== e.pointerId) return;
    updateFromClientX(e.clientX);
  };

  const finishPointerDrag = (e: PointerEvent<HTMLDivElement>) => {
    if (activePointerIdRef.current !== e.pointerId) return;
    activePointerIdRef.current = null;
    if (e.currentTarget.hasPointerCapture(e.pointerId)) {
      e.currentTarget.releasePointerCapture(e.pointerId);
    }
    setAnnouncedPos(Math.round(posRef.current));
  };

  const handleSliderKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
    let next: number | null = null;
    if (e.key === 'ArrowLeft') next = posRef.current - 5;
    else if (e.key === 'ArrowRight') next = posRef.current + 5;
    else if (e.key === 'Home') next = 0;
    else if (e.key === 'End') next = 100;

    if (next !== null) {
      e.preventDefault();
      applySliderPosition(next);
      setAnnouncedPos(Math.round(posRef.current));
    }
  };

  const showResult = Boolean(activeEntry) && !isRunning;

  return (
    <div className="space-y-4 lg:sticky lg:top-24">
      {/* Main Mirror Frame */}
      <div className="relative mx-auto aspect-[3/4] w-full max-w-[500px] overflow-hidden rounded-[28px] border border-sand bg-stone shadow-md">
        {showResult && activeEntry ? (
          <div
            ref={sliderRef}
            role="slider"
            tabIndex={0}
            aria-label="So sánh trước và sau khi thử đồ AI"
            aria-valuemin={0}
            aria-valuemax={100}
            aria-valuenow={announcedPos}
            onPointerDown={handlePointerDown}
            onPointerMove={handlePointerMove}
            onPointerUp={finishPointerDrag}
            onPointerCancel={finishPointerDrag}
            onKeyDown={handleSliderKeyDown}
            className="relative h-full w-full cursor-ew-resize touch-none select-none focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-terra-ink"
          >
            <img
              src={activeEntry.resultUrl}
              alt={`Kết quả mặc thử: ${activeEntry.garmentNames.join(', ')}`}
              draggable={false}
              className="absolute inset-0 h-full w-full object-cover object-top"
            />
            <img
              ref={beforeImgRef}
              src={activeEntry.beforeUrl}
              alt={`Ảnh gốc: ${activeEntry.personLabel}`}
              draggable={false}
              className="absolute inset-0 h-full w-full object-cover object-top"
              style={{ clipPath: 'inset(0 48% 0 0)' }}
            />

            <div
              ref={dividerRef}
              aria-hidden="true"
              className="pointer-events-none absolute inset-y-0 w-px bg-surface shadow-[0_0_0_1px_rgba(24,23,21,0.12)]"
              style={{ left: '52%' }}
            >
              <div className="absolute left-1/2 top-1/2 flex h-11 w-11 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full border border-sand bg-surface text-ink shadow-md">
                <ChevronsLeftRight className="h-4 w-4" aria-hidden="true" />
              </div>
            </div>

            <span className="pointer-events-none absolute bottom-4 left-4 rounded-full border border-sand bg-surface/95 px-3 py-1.5 text-xs font-medium text-ink shadow-xs">
              Trước khi thử
            </span>
            <span className="pointer-events-none absolute bottom-4 right-4 rounded-full border border-terra/25 bg-terra-wash/95 px-3 py-1.5 text-xs font-medium text-terra-ink shadow-xs">
              Sau khi mặc thử AI
            </span>
          </div>
        ) : (
          <div className="relative h-full w-full">
            {personPreviewUrl ? (
              <img
                src={personPreviewUrl}
                alt={personLabel}
                className="h-full w-full object-cover object-top"
              />
            ) : (
              <div className="flex h-full w-full flex-col items-center justify-center px-6 text-center">
                <span className="mb-3 flex h-14 w-14 items-center justify-center rounded-full border border-sand bg-surface text-umber">
                  <ImagePlus className="h-6 w-6" aria-hidden="true" />
                </span>
                <p className="m-0 font-serif text-lg text-ink">Chưa có ảnh cá nhân</p>
                <p className="m-0 mt-1 max-w-[260px] text-xs leading-relaxed text-umber">
                  Chọn một tấm ảnh toàn thân ở cột bên phải hoặc chuyển về người mẫu có sẵn.
                </p>
              </div>
            )}

            <span className="pointer-events-none absolute left-4 top-4 rounded-full border border-sand bg-surface/92 px-3 py-1 text-xs font-medium text-ink backdrop-blur-xs">
              {personLabel}
            </span>

            <AnimatePresence>
            {selectedGarments.length > 0 && (
              <motion.div
                initial={prefersReduced ? false : { opacity: 0, y: 8 }}
                animate={{ opacity: 1, y: 0 }}
                exit={prefersReduced ? undefined : { opacity: 0, y: 6 }}
                transition={{ duration: 0.18, ease: [0.23, 1, 0.32, 1] }}
                className="pointer-events-none absolute inset-x-4 bottom-4 rounded-2xl border border-sand bg-surface/92 p-3 shadow-xs backdrop-blur-sm"
              >
                <div className="flex items-center justify-between gap-3">
                  <div className="flex items-center -space-x-2">
                    {selectedGarments.map((item) => {
                      const imgUrl = resolveGarmentImageUrl(item);
                      return (
                        <div
                          key={item.id}
                          className="h-12 w-10 overflow-hidden rounded-xl border border-surface bg-stone shadow-xs"
                        >
                          {imgUrl ? (
                            <img
                              src={imgUrl}
                              alt={item.name}
                              className="h-full w-full object-cover"
                            />
                          ) : (
                            <div className="flex h-full w-full items-center justify-center text-umber">
                              <Shirt className="h-4 w-4" aria-hidden="true" />
                            </div>
                          )}
                        </div>
                      );
                    })}
                  </div>
                  <div className="min-w-0 text-right">
                    <p className="m-0 text-xs font-semibold text-ink tabular-nums">
                      Sẵn sàng thử {selectedGarments.length} món
                    </p>
                    <p className="m-0 truncate text-xs text-umber">
                      {selectedGarments.map((g) => g.name).join(' · ')}
                    </p>
                  </div>
                </div>
              </motion.div>
            )}
            </AnimatePresence>
          </div>
        )}

        {/* Fitting Room 2-Curtain Overlay (clean linen fabric, zero center popup) */}
        <AnimatePresence>
          {isRunning && (
            <motion.div
              key="tryon-curtain"
              aria-hidden="true"
              initial={prefersReduced ? { opacity: 0 } : { opacity: 1 }}
              animate={{ opacity: 1 }}
              exit={prefersReduced ? { opacity: 0 } : { opacity: 1 }}
              transition={prefersReduced ? { duration: 0.18 } : { duration: 0.62 }}
              className="pointer-events-none absolute inset-0 z-20 overflow-hidden"
            >
              {/* Subtle warm backdrop behind curtain top edge */}
              <div
                className="absolute inset-x-0 top-0 h-5"
                style={{
                  background:
                    'linear-gradient(180deg, rgba(24,23,21,0.18) 0%, rgba(24,23,21,0) 100%)',
                }}
              />

              {/* Brushed brass curtain rod */}
              <motion.div
                initial={{ opacity: 0 }}
                animate={{
                  opacity: 1,
                  transition: prefersReduced ? { duration: 0.16 } : { duration: 0.22, delay: 0.04 },
                }}
                exit={{
                  opacity: 0,
                  transition: prefersReduced ? { duration: 0.16 } : { duration: 0.22, delay: 0.36 },
                }}
                className="absolute inset-x-3 top-3 z-30 flex items-center"
              >
                <span className="h-3.5 w-3.5 shrink-0 rounded-full border border-[#6e5028]/50 bg-[#c9a86d] shadow-xs" />
                <div
                  className="h-[7px] flex-1 shadow-[0_2px_6px_rgba(24,23,21,0.22)]"
                  style={{
                    background:
                      'linear-gradient(180deg, #7a5b32 0%, #c8a96e 35%, #ead8aa 55%, #8f6e3f 100%)',
                  }}
                />
                <span className="h-3.5 w-3.5 shrink-0 rounded-full border border-[#6e5028]/50 bg-[#c9a86d] shadow-xs" />
              </motion.div>

              {/* Left linen curtain panel */}
              <motion.div
                initial={prefersReduced ? { opacity: 0 } : { x: '-104%' }}
                animate={prefersReduced ? { opacity: 1 } : { x: '0%' }}
                exit={prefersReduced ? { opacity: 0 } : { x: '-104%' }}
                transition={
                  prefersReduced
                    ? { duration: 0.18 }
                    : { duration: 0.56, ease: [0.22, 1, 0.36, 1] }
                }
                className="absolute bottom-0 left-0 top-3.5 z-20 w-[51.5%] shadow-[8px_0_24px_rgba(24,23,21,0.14)]"
                style={{
                  background:
                    'linear-gradient(90deg, #dfd2bc 0%, #f5efe4 8%, #e4d7c2 18%, #f7f2e8 28%, #e1d4be 39%, #f4ede1 50%, #ddd0ba 61%, #f6f0e6 72%, #e2d5bf 83%, #efe7d9 93%, #d6c7ae 100%)',
                }}
              >
                {/* Brass eyelet rings sliding with left panel */}
                <div className="absolute -top-1.5 inset-x-0 flex justify-around px-2">
                  {[0, 1, 2, 3, 4, 5].map((idx) => (
                    <span
                      key={idx}
                      className="h-3.5 w-3.5 rounded-full border-2 border-[#a8864c] bg-transparent shadow-xs"
                    />
                  ))}
                </div>

                {/* Vertical drapery depth + gentle breathing fabric sheen */}
                <div
                  className="absolute inset-0"
                  style={{
                    background:
                      'linear-gradient(180deg, rgba(24,23,21,0.10) 0%, rgba(255,255,255,0.06) 24%, rgba(24,23,21,0.08) 100%)',
                  }}
                />
                {!prefersReduced && (
                  <motion.div
                    animate={{ opacity: [0.04, 0.16, 0.04] }}
                    transition={{ duration: 3.2, repeat: Infinity, ease: 'easeInOut' }}
                    className="absolute inset-0 bg-surface"
                  />
                )}
              </motion.div>

              {/* Right linen curtain panel */}
              <motion.div
                initial={prefersReduced ? { opacity: 0 } : { x: '104%' }}
                animate={prefersReduced ? { opacity: 1 } : { x: '0%' }}
                exit={prefersReduced ? { opacity: 0 } : { x: '104%' }}
                transition={
                  prefersReduced
                    ? { duration: 0.18 }
                    : { duration: 0.56, ease: [0.22, 1, 0.36, 1] }
                }
                className="absolute bottom-0 right-0 top-3.5 z-10 w-[51.5%] shadow-[-8px_0_24px_rgba(24,23,21,0.12)]"
                style={{
                  background:
                    'linear-gradient(270deg, #dfd2bc 0%, #f5efe4 8%, #e4d7c2 18%, #f7f2e8 28%, #e1d4be 39%, #f4ede1 50%, #ddd0ba 61%, #f6f0e6 72%, #e2d5bf 83%, #efe7d9 93%, #d6c7ae 100%)',
                }}
              >
                {/* Brass eyelet rings sliding with right panel */}
                <div className="absolute -top-1.5 inset-x-0 flex justify-around px-2">
                  {[0, 1, 2, 3, 4, 5].map((idx) => (
                    <span
                      key={idx}
                      className="h-3.5 w-3.5 rounded-full border-2 border-[#a8864c] bg-transparent shadow-xs"
                    />
                  ))}
                </div>

                <div
                  className="absolute inset-0"
                  style={{
                    background:
                      'linear-gradient(180deg, rgba(24,23,21,0.10) 0%, rgba(255,255,255,0.06) 24%, rgba(24,23,21,0.08) 100%)',
                  }}
                />
                {!prefersReduced && (
                  <motion.div
                    animate={{ opacity: [0.04, 0.16, 0.04] }}
                    transition={{ duration: 3.2, delay: 0.4, repeat: Infinity, ease: 'easeInOut' }}
                    className="absolute inset-0 bg-surface"
                  />
                )}
              </motion.div>

              <AtelierScanBeam variant="mirror" />
            </motion.div>
          )}
        </AnimatePresence>
      </div>

      {/* Below-Mirror Running Status Bar */}
      <AnimatePresence>
      {isRunning && (
        <motion.div
          initial={prefersReduced ? false : { opacity: 0, y: 6 }}
          animate={{ opacity: 1, y: 0 }}
          exit={prefersReduced ? undefined : { opacity: 0, y: -4 }}
          transition={{ duration: 0.2, ease: [0.23, 1, 0.32, 1] }}
          role="status"
          aria-live="polite"
          className="mx-auto flex w-full max-w-[500px] flex-wrap items-center justify-between gap-3 rounded-2xl border border-sand bg-surface px-4 py-3"
        >
          <div className="flex min-w-0 flex-1 items-center gap-3">
            <span
              aria-hidden="true"
              className={`h-2.5 w-2.5 shrink-0 rounded-full bg-terra ${
                prefersReduced ? '' : 'animate-pulse'
              }`}
            />
            <div className="min-w-0">
              <p className="m-0 truncate text-sm font-medium text-ink">
                {runStage === 'preparing'
                  ? 'Đang chuẩn bị ảnh…'
                  : 'Đang mặc thử đồ AI…'}
              </p>
              <p className="m-0 mt-0.5 text-xs text-umber tabular-nums">
                {elapsedSeconds > 0
                  ? `Đã chờ ${elapsedSeconds}s · thường mất 15–40 giây`
                  : 'Rèm sẽ tự mở ra ngay khi hoàn tất'}
              </p>
            </div>
          </div>

          <button
            type="button"
            onClick={onCancelRun}
            className="btn-secondary !min-h-[44px] !px-4 text-xs"
          >
            Hủy lượt thử
          </button>
        </motion.div>
      )}
      </AnimatePresence>

      {/* Result Action Bar */}
      <AnimatePresence>
      {showResult && activeEntry && (
        <motion.div
          initial={prefersReduced ? false : { opacity: 0, y: 6 }}
          animate={{ opacity: 1, y: 0 }}
          exit={prefersReduced ? undefined : { opacity: 0, y: -4 }}
          transition={{ duration: 0.2, ease: [0.23, 1, 0.32, 1] }}
          className="mx-auto flex w-full max-w-[500px] flex-wrap items-center justify-between gap-3 rounded-2xl border border-sand bg-surface px-4 py-3"
        >
          <div className="min-w-0 flex-1">
            <div className="flex items-center gap-1.5">
              <Sparkles className="h-3.5 w-3.5 shrink-0 text-terra-ink" aria-hidden="true" />
              <p className="m-0 truncate text-sm font-medium text-ink">
                {activeEntry.garmentNames.join(' + ')}
              </p>
            </div>
            <p className="m-0 mt-0.5 text-xs text-umber">
              Kéo thanh giữa ảnh để so sánh Trước &amp; Sau
            </p>
          </div>

          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => onDownloadResult(activeEntry)}
              className="btn-secondary !min-h-[44px] !px-4 text-xs"
            >
              <Download className="h-4 w-4" aria-hidden="true" />
              <span>Tải ảnh về máy</span>
            </button>
            <button
              type="button"
              onClick={onCloseResult}
              aria-label="Quay lại ảnh mẫu ban đầu"
              className="btn-ghost !min-h-[44px] !px-3 text-xs"
            >
              <RotateCcw className="h-4 w-4" aria-hidden="true" />
              <span className="hidden sm:inline">Đóng kết quả</span>
            </button>
          </div>
        </motion.div>
      )}
      </AnimatePresence>

      {/* In-Session Comparison History Strip */}
      {history.length > 0 && (
        <section
          aria-label="Các bộ vừa thử trong phiên"
          className="mx-auto w-full max-w-[500px] space-y-2.5"
        >
          <div className="flex flex-wrap items-baseline justify-between gap-2">
            <p className="m-0 text-xs font-medium text-ink tabular-nums">
              Các bộ vừa thử trong phiên ({history.length}/{MAX_SESSION_TRY_ON_HISTORY})
            </p>
            <p className="m-0 text-xs text-umber">
              Giữ tạm trên máy, đóng trang tự xóa
            </p>
          </div>

          <div className="no-scrollbar flex gap-2.5 overflow-x-auto pb-1">
            {history.map((entry) => {
              const isActive = activeEntry?.id === entry.id && showResult;
              return (
                <button
                  key={entry.id}
                  type="button"
                  onClick={() => onSelectHistory(entry)}
                  disabled={isRunning}
                  aria-pressed={isActive}
                  className={`flex min-h-[44px] w-[104px] shrink-0 flex-col overflow-hidden rounded-2xl border bg-surface p-1.5 text-left transition-colors cursor-pointer disabled:opacity-55 ${
                    isActive
                      ? 'border-espresso ring-1 ring-espresso'
                      : 'border-sand hover:border-terra/50'
                  }`}
                >
                  <div className="aspect-[3/4] w-full overflow-hidden rounded-xl bg-stone">
                    <img
                      src={entry.resultUrl}
                      alt={entry.garmentNames.join(' + ')}
                      className="h-full w-full object-cover object-top"
                    />
                  </div>
                  <span className="mt-1.5 block w-full truncate text-xs font-medium text-ink">
                    {entry.garmentNames[0] ?? 'Bộ đồ'}
                    {entry.garmentNames.length > 1 ? ` +${entry.garmentNames.length - 1}` : ''}
                  </span>
                </button>
              );
            })}
          </div>
        </section>
      )}
    </div>
  );
}
