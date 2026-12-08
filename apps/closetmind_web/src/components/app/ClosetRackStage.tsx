import { useCallback, useEffect, useState } from 'react';
import { AnimatePresence, motion, useReducedMotion, type PanInfo } from 'motion/react';
import { BurstReactionButton } from '../motion/AtelierMotion';
import { Check, ChevronLeft, ChevronRight, Heart, Loader2, Shirt } from 'lucide-react';
import type { GarmentItem } from '../../data/sampleGarments';
import { resolveGarmentImageUrl } from '../../data/wardrobeRepo';
import { colorLabel, colorSwatch } from '../../data/wardrobeCatalog';
import { formatRackCounter, getDepthStageSlots, type DepthSlotOffset } from './rackHelpers';

function getDepthVisuals(offset: DepthSlotOffset) {
  switch (offset) {
    case 0:
      return {
        x: '0%',
        scale: 1,
        opacity: 1,
        filter: 'blur(0px)',
        zIndex: 30,
      };
    case -1:
    case 1:
      return {
        x: `${offset * 94}%`,
        scale: 0.76,
        opacity: 0.46,
        filter: 'blur(4px)',
        zIndex: 20,
      };
    case -2:
    case 2:
      return {
        x: `${offset * 76}%`,
        scale: 0.56,
        opacity: 0.2,
        filter: 'blur(8px)',
        zIndex: 10,
      };
  }
}

export function ClosetRackStage({
  items,
  activeId,
  onActiveChange,
  onOpenDetail,
  onToggleFavorite,
  onMarkWorn,
  favoriteBusyIds,
  wornBusy,
  keyboardEnabled = true,
}: {
  items: GarmentItem[];
  activeId: string | null;
  onActiveChange: (id: string) => void;
  onOpenDetail: (item: GarmentItem) => void;
  onToggleFavorite: (item: GarmentItem) => Promise<void>;
  onMarkWorn: (item: GarmentItem) => Promise<void>;
  favoriteBusyIds: Record<string, boolean>;
  wornBusy: boolean;
  keyboardEnabled?: boolean;
}) {
  const prefersReduced = useReducedMotion();
  const [direction, setDirection] = useState<1 | -1>(1);
  const [failedIds, setFailedIds] = useState<Record<string, boolean>>({});
  const [justMarkedWorn, setJustMarkedWorn] = useState(false);

  const activeIndex = Math.max(
    0,
    items.findIndex((g) => g.id === activeId),
  );
  const activeItem = items[activeIndex] ?? items[0];

  useEffect(() => {
    setJustMarkedWorn(false);
  }, [activeItem?.id]);

  const stepBy = useCallback(
    (delta: 1 | -1) => {
      if (items.length <= 1) return;
      setDirection(delta);
      const nextIndex = (activeIndex + delta + items.length) % items.length;
      onActiveChange(items[nextIndex].id);
    },
    [activeIndex, items, onActiveChange],
  );

  useEffect(() => {
    if (!keyboardEnabled || items.length <= 1) return;
    const onKeyDown = (e: KeyboardEvent) => {
      const tag = (document.activeElement?.tagName ?? '').toUpperCase();
      if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT') return;
      if (e.key === 'ArrowLeft') {
        e.preventDefault();
        stepBy(-1);
      } else if (e.key === 'ArrowRight') {
        e.preventDefault();
        stepBy(1);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [keyboardEnabled, items.length, stepBy]);

  if (!activeItem) return null;

  const slots = getDepthStageSlots(items.length, activeIndex);
  const primaryColorCode = activeItem.colors[0] ?? 'other';
  const primaryColorName = colorLabel(primaryColorCode).toUpperCase();

  const handleDragEnd = (_event: MouseEvent | TouchEvent | PointerEvent, info: PanInfo) => {
    if (items.length <= 1) return;
    if (info.offset.x < -55 || info.velocity.x < -320) {
      stepBy(1);
    } else if (info.offset.x > 55 || info.velocity.x > 320) {
      stepBy(-1);
    }
  };

  const handleMarkWornClick = async () => {
    if (wornBusy) return;
    await onMarkWorn(activeItem);
    setJustMarkedWorn(true);
    window.setTimeout(() => setJustMarkedWorn(false), 2200);
  };

  const progressPercent = ((activeIndex + 1) / items.length) * 100;

  return (
    <section aria-label="Trưng bày tủ đồ" className="relative bg-alabaster pb-4">
      {/* Simultaneous Continuous Depth Stage */}
      <div className="relative mx-auto flex h-[360px] w-full max-w-[1120px] items-center justify-center overflow-hidden sm:h-[430px] lg:h-[460px]">
        <AnimatePresence initial={false} custom={direction}>
          {slots.map((slot) => {
            const slotItem = items[slot.index];
            if (!slotItem) return null;

            const isCenter = slot.offset === 0;
            const isMidSide = slot.offset === -1 || slot.offset === 1;
            const isFarSide = slot.offset === -2 || slot.offset === 2;
            const visuals = getDepthVisuals(slot.offset);
            const imgUrl = resolveGarmentImageUrl(slotItem);
            const imgFailed = Boolean(failedIds[slotItem.id]);
            const favBusy = Boolean(favoriteBusyIds[slotItem.id]);

            return (
              <motion.div
                key={slotItem.id}
                custom={direction}
                initial={
                  prefersReduced
                    ? { opacity: 0 }
                    : {
                        x: `${direction * 165}%`,
                        scale: 0.46,
                        opacity: 0,
                        filter: 'blur(12px)',
                        zIndex: 5,
                      }
                }
                animate={
                  prefersReduced
                    ? {
                        x: visuals.x,
                        scale: visuals.scale,
                        opacity: visuals.opacity,
                        filter: visuals.filter,
                        zIndex: visuals.zIndex,
                      }
                    : visuals
                }
                exit={
                  prefersReduced
                    ? { opacity: 0 }
                    : {
                        x: `${direction * -165}%`,
                        scale: 0.46,
                        opacity: 0,
                        filter: 'blur(12px)',
                        zIndex: 5,
                      }
                }
                transition={
                  prefersReduced
                    ? { duration: 0 }
                    : { type: 'spring', stiffness: 250, damping: 28, mass: 0.9 }
                }
                drag={isCenter && items.length > 1 && !prefersReduced ? 'x' : false}
                dragConstraints={{ left: 0, right: 0 }}
                dragElastic={0.14}
                onDragEnd={isCenter ? handleDragEnd : undefined}
                style={{ zIndex: visuals.zIndex }}
                className={`absolute aspect-[3/4] w-[252px] sm:w-[300px] lg:w-[324px] ${
                  isFarSide ? 'pointer-events-none hidden lg:block' : ''
                } ${
                  isCenter && items.length > 1 && !prefersReduced
                    ? 'cursor-grab active:cursor-grabbing'
                    : ''
                }`}
              >
                <div
                  className={`relative h-full w-full overflow-hidden rounded-2xl border border-sand bg-surface ${
                    isCenter ? 'shadow-xl' : 'shadow-sm'
                  }`}
                >
                  {isCenter ? (
                    <>
                      <button
                        type="button"
                        onClick={() => onOpenDetail(slotItem)}
                        aria-label={`Mở chi tiết ${slotItem.name}`}
                        className="block h-full w-full cursor-pointer border-0 bg-transparent p-0"
                      >
                        {imgUrl && !imgFailed ? (
                          <img
                            src={imgUrl}
                            alt={slotItem.name}
                            onError={() =>
                              setFailedIds((prev) => ({ ...prev, [slotItem.id]: true }))
                            }
                            draggable={false}
                            className="h-full w-full object-cover"
                          />
                        ) : (
                          <div className="flex h-full w-full items-center justify-center bg-stone text-umber">
                            <Shirt className="h-12 w-12" aria-hidden="true" />
                          </div>
                        )}
                      </button>

                      <BurstReactionButton
                        active={slotItem.isFavorite}
                        onClick={(e) => {
                          e.stopPropagation();
                          void onToggleFavorite(slotItem);
                        }}
                        disabled={favBusy}
                        ariaPressed={slotItem.isFavorite}
                        ariaLabel={
                          slotItem.isFavorite
                            ? `Bỏ yêu thích ${slotItem.name}`
                            : `Yêu thích ${slotItem.name}`
                        }
                        className={`absolute right-3 top-3 flex h-11 w-11 items-center justify-center rounded-full border backdrop-blur-xs transition-colors disabled:opacity-60 ${
                          slotItem.isFavorite
                            ? 'border-terra/35 bg-terra-wash text-terra-ink'
                            : 'border-sand bg-surface/90 text-umber hover:text-ink'
                        }`}
                      >
                        {favBusy ? (
                          <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                        ) : (
                          <Heart
                            className={`h-4 w-4 ${slotItem.isFavorite ? 'fill-current' : ''}`}
                            aria-hidden="true"
                          />
                        )}
                      </BurstReactionButton>
                    </>
                  ) : isMidSide ? (
                    <button
                      type="button"
                      onClick={() => {
                        setDirection(slot.offset > 0 ? 1 : -1);
                        onActiveChange(slotItem.id);
                      }}
                      aria-label={`Chọn ${slotItem.name}`}
                      className="block h-full w-full cursor-pointer border-0 bg-transparent p-0"
                    >
                      {imgUrl && !imgFailed ? (
                        <img
                          src={imgUrl}
                          alt=""
                          onError={() =>
                            setFailedIds((prev) => ({ ...prev, [slotItem.id]: true }))
                          }
                          draggable={false}
                          className="h-full w-full object-cover"
                        />
                      ) : (
                        <div className="flex h-full w-full items-center justify-center bg-stone text-umber">
                          <Shirt className="h-10 w-10" aria-hidden="true" />
                        </div>
                      )}
                    </button>
                  ) : (
                    <div aria-hidden="true" className="h-full w-full">
                      {imgUrl && !imgFailed ? (
                        <img
                          src={imgUrl}
                          alt=""
                          onError={() =>
                            setFailedIds((prev) => ({ ...prev, [slotItem.id]: true }))
                          }
                          draggable={false}
                          className="h-full w-full object-cover"
                        />
                      ) : (
                        <div className="flex h-full w-full items-center justify-center bg-stone text-umber">
                          <Shirt className="h-10 w-10" aria-hidden="true" />
                        </div>
                      )}
                    </div>
                  )}
                </div>
              </motion.div>
            );
          })}
        </AnimatePresence>

        {/* Left / Right Navigation Arrows */}
        {items.length > 1 && (
          <>
            <button
              type="button"
              onClick={() => stepBy(-1)}
              aria-label="Món đồ trước"
              className="absolute left-2 top-1/2 z-40 flex h-11 w-11 -translate-y-1/2 items-center justify-center rounded-full border border-sand bg-surface/95 text-ink shadow-sm transition-[transform,background-color,color] duration-150 hover:bg-stone active:scale-[0.92] cursor-pointer sm:left-6 lg:left-8"
            >
              <ChevronLeft className="h-5 w-5" aria-hidden="true" />
            </button>

            <button
              type="button"
              onClick={() => stepBy(1)}
              aria-label="Món đồ tiếp theo"
              className="absolute right-2 top-1/2 z-40 flex h-11 w-11 -translate-y-1/2 items-center justify-center rounded-full border border-sand bg-surface/95 text-ink shadow-sm transition-[transform,background-color,color] duration-150 hover:bg-stone active:scale-[0.92] cursor-pointer sm:right-6 lg:right-8"
            >
              <ChevronRight className="h-5 w-5" aria-hidden="true" />
            </button>
          </>
        )}
      </div>

      {/* Editorial Caption & Action Zone (24px group separation) */}
      <div className="mx-auto mt-6 flex max-w-lg flex-col items-center text-center">
        <AnimatePresence mode="wait">
          <motion.div
            key={activeItem.id}
            initial={prefersReduced ? false : { opacity: 0, y: 4 }}
            animate={prefersReduced ? undefined : { opacity: 1, y: 0 }}
            exit={prefersReduced ? undefined : { opacity: 0, y: -4 }}
            transition={prefersReduced ? { duration: 0 } : { duration: 0.16 }}
            className="flex flex-col items-center"
          >
            <p className="m-0 flex flex-wrap items-center justify-center gap-2 text-xs font-medium uppercase tracking-[0.14em] text-umber tabular-nums">
              <span>{formatRackCounter(activeIndex, items.length)}</span>
              <span aria-hidden="true">·</span>
              <span className="inline-flex items-center gap-1.5 text-ink">
                <span
                  className="h-2.5 w-2.5 rounded-full border border-ink/15"
                  style={{ backgroundColor: colorSwatch(primaryColorCode) }}
                  aria-hidden="true"
                />
                {primaryColorName}
              </span>
              <span aria-hidden="true">·</span>
              <span>Mặc {activeItem.wearCount} lần</span>
              {activeItem.isSample && (
                <>
                  <span aria-hidden="true">·</span>
                  <span>Mẫu</span>
                </>
              )}
            </p>

            <h2 className="m-0 mt-2 font-serif text-2xl font-medium leading-tight text-ink sm:text-3xl">
              {activeItem.name}
            </h2>
          </motion.div>
        </AnimatePresence>

        {/* Action Row (16px gap, >=44px targets) */}
        <div className="mt-6 flex flex-wrap items-center justify-center gap-4">
          <button
            type="button"
            onClick={() => onOpenDetail(activeItem)}
            className="btn-primary"
          >
            Xem chi tiết
          </button>

          <button
            type="button"
            onClick={() => void handleMarkWornClick()}
            disabled={wornBusy}
            className="btn-secondary"
          >
            <AnimatePresence mode="wait" initial={false}>
              <motion.span
                key={wornBusy ? 'busy' : justMarkedWorn ? 'done' : 'idle'}
                initial={prefersReduced ? false : { opacity: 0, y: 3 }}
                animate={{ opacity: 1, y: 0 }}
                exit={prefersReduced ? undefined : { opacity: 0, y: -3 }}
                transition={{ duration: 0.14 }}
                className="inline-flex items-center gap-2"
              >
                {wornBusy ? (
                  <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                ) : justMarkedWorn ? (
                  <Check className="h-4 w-4 text-sage" aria-hidden="true" />
                ) : null}
                <span>{justMarkedWorn ? 'Đã ghi nhận hôm nay' : 'Đã mặc hôm nay'}</span>
              </motion.span>
            </AnimatePresence>
          </button>
        </div>

        {/* Quiet Editorial Position Bar */}
        {items.length > 1 && (
          <div
            aria-label="Tiến độ xem tủ đồ"
            className="mt-6 h-0.5 w-40 overflow-hidden rounded-full bg-sand"
          >
            <div
              className="h-full bg-espresso transition-all duration-300"
              style={{ width: `${progressPercent}%` }}
            />
          </div>
        )}
      </div>
    </section>
  );
}
