import { useEffect, useState } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { BurstReactionButton } from '../motion/AtelierMotion';
import { Check, Heart, Loader2, Pencil, Shirt, Sparkles, Trash2, X } from 'lucide-react';
import type { GarmentItem } from '../../data/sampleGarments';
import { isTryOnClothingSupported } from '../../data/tryOnModels';
import { resolveGarmentImageUrl } from '../../data/wardrobeRepo';
import {
  categoryLabel,
  colorLabel,
  colorSwatch,
  fitLabel,
  formalityLabel,
  formatLastWorn,
  formatVnd,
  occasionLabel,
  patternLabel,
  weatherWeightLabel,
} from '../../data/wardrobeCatalog';

export function GarmentDetailDrawer({
  item,
  onClose,
  onToggleFavorite,
  onMarkWorn,
  onTryOn,
  onEdit,
  onDelete,
  mutatingFavorite = false,
  mutatingWorn = false,
  mutatingDelete = false,
  actionError = null,
}: {
  item: GarmentItem | null;
  onClose: () => void;
  onToggleFavorite: (item: GarmentItem) => Promise<void>;
  onMarkWorn: (item: GarmentItem) => Promise<void>;
  onTryOn?: (item: GarmentItem) => void;
  onEdit?: (item: GarmentItem) => void;
  onDelete?: (item: GarmentItem) => Promise<void>;
  mutatingFavorite?: boolean;
  mutatingWorn?: boolean;
  mutatingDelete?: boolean;
  actionError?: string | null;
}) {
  const prefersReduced = useReducedMotion();
  const [imgError, setImgError] = useState(false);
  const [justMarkedWorn, setJustMarkedWorn] = useState(false);
  const [confirmingDelete, setConfirmingDelete] = useState(false);

  useEffect(() => {
    setImgError(false);
    setJustMarkedWorn(false);
    setConfirmingDelete(false);
  }, [item?.id]);

  useEffect(() => {
    if (!item) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && !mutatingDelete) onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [item, mutatingDelete, onClose]);

  const imgUrl = item ? resolveGarmentImageUrl(item) : null;

  const handleMarkWornClick = async () => {
    if (!item || mutatingWorn) return;
    await onMarkWorn(item);
    setJustMarkedWorn(true);
    window.setTimeout(() => setJustMarkedWorn(false), 2200);
  };

  return (
    <AnimatePresence>
      {item && (
        <div
          className="fixed inset-0 z-50 flex justify-end"
          role="dialog"
          aria-modal="true"
          aria-labelledby="garment-drawer-title"
        >
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: prefersReduced ? 0 : 0.18 }}
            onClick={onClose}
            className="fixed inset-0 bg-ink/35 backdrop-blur-[2px]"
          />

          <motion.div
            initial={prefersReduced ? { opacity: 0 } : { x: '100%' }}
            animate={prefersReduced ? { opacity: 1 } : { x: 0 }}
            exit={prefersReduced ? { opacity: 0 } : { x: '100%' }}
            transition={
              prefersReduced
                ? { duration: 0 }
                : { type: 'spring', stiffness: 320, damping: 32 }
            }
            className="relative z-10 flex h-full w-full max-w-[460px] flex-col overflow-y-auto overscroll-contain border-l border-sand bg-alabaster p-6 text-ink shadow-2xl"
          >
            <div className="mb-5 flex items-center justify-between gap-4">
              <div className="flex items-center gap-2">
                <span className="rounded-full border border-terra/25 bg-terra-wash px-3 py-1 text-xs font-medium text-terra-ink">
                  {categoryLabel(item.category)}
                </span>
                {item.isSample && (
                  <span className="rounded-full border border-sand bg-surface px-3 py-1 text-xs text-umber">
                    Đồ mẫu
                  </span>
                )}
              </div>

              <button
                type="button"
                onClick={onClose}
                aria-label="Đóng chi tiết món đồ"
                className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-surface text-ink transition-colors hover:bg-stone cursor-pointer"
              >
                <X className="h-5 w-5" aria-hidden="true" />
              </button>
            </div>

            <div className="mb-5 aspect-[4/5] w-full overflow-hidden rounded-2xl border border-sand bg-stone">
              {imgUrl && !imgError ? (
                <img
                  src={imgUrl}
                  alt={item.name}
                  onError={() => setImgError(true)}
                  className="h-full w-full object-cover"
                />
              ) : (
                <div className="flex h-full w-full items-center justify-center text-umber">
                  <Shirt className="h-12 w-12" aria-hidden="true" />
                </div>
              )}
            </div>

            <div className="mb-5">
              <h2 id="garment-drawer-title" className="m-0 text-2xl text-ink sm:text-3xl">
                {item.name}
              </h2>
              {item.subcategory && (
                <p className="m-0 mt-1 text-sm text-umber">{item.subcategory}</p>
              )}
            </div>

            {/* Real Firestore actions */}
            <div className="mb-5 grid grid-cols-1 gap-2.5 sm:grid-cols-2">
              <button
                type="button"
                onClick={handleMarkWornClick}
                disabled={mutatingWorn}
                className="btn-primary w-full"
              >
                {mutatingWorn ? (
                  <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                ) : justMarkedWorn ? (
                  <Check className="h-4 w-4" aria-hidden="true" />
                ) : null}
                {justMarkedWorn ? 'Đã ghi nhận hôm nay' : 'Đã mặc hôm nay'}
              </button>

              <BurstReactionButton
                active={item.isFavorite}
                onClick={() => void onToggleFavorite(item)}
                disabled={mutatingFavorite}
                ariaPressed={item.isFavorite}
                className={`inline-flex min-h-[44px] w-full items-center justify-center gap-2 rounded-full border px-5 text-sm font-medium transition-colors disabled:opacity-55 ${
                  item.isFavorite
                    ? 'border-terra/35 bg-terra-wash text-terra-ink'
                    : 'border-sand bg-surface text-ink hover:bg-stone'
                }`}
              >
                {mutatingFavorite ? (
                  <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                ) : (
                  <Heart
                    className={`h-4 w-4 ${item.isFavorite ? 'fill-current' : ''}`}
                    aria-hidden="true"
                  />
                )}
                {item.isFavorite ? 'Đã yêu thích' : 'Yêu thích'}
              </BurstReactionButton>
            </div>

            {onTryOn && isTryOnClothingSupported(item) && (
              <button
                type="button"
                onClick={() => onTryOn(item)}
                className="btn-secondary mb-5 w-full"
              >
                <Sparkles className="h-4 w-4 text-terra-ink" aria-hidden="true" />
                <span>Thử món này với AI</span>
              </button>
            )}

            {actionError && (
              <div
                role="alert"
                className="mb-5 rounded-2xl border border-danger/25 bg-danger-bg px-3.5 py-2.5 text-xs text-danger"
              >
                {actionError}
              </div>
            )}

            {/* Metadata table */}
            <dl className="mb-6 grid grid-cols-2 gap-3 rounded-2xl border border-sand bg-surface p-4 text-sm">
              <div>
                <dt className="text-xs text-umber">Số lần mặc</dt>
                <dd className="m-0 mt-0.5 font-semibold text-ink tabular-nums">
                  {item.wearCount} lần
                </dd>
              </div>
              <div>
                <dt className="text-xs text-umber">Mặc gần nhất</dt>
                <dd className="m-0 mt-0.5 font-medium text-ink">
                  {formatLastWorn(item.lastWornAt)}
                </dd>
              </div>
              {item.price != null && (
                <div>
                  <dt className="text-xs text-umber">Giá mua</dt>
                  <dd className="m-0 mt-0.5 font-semibold text-ink tabular-nums">
                    {formatVnd(item.price)}
                  </dd>
                </div>
              )}
              {patternLabel(item.pattern) && (
                <div>
                  <dt className="text-xs text-umber">Họa tiết</dt>
                  <dd className="m-0 mt-0.5 text-ink">{patternLabel(item.pattern)}</dd>
                </div>
              )}
              {fitLabel(item.fit) && (
                <div>
                  <dt className="text-xs text-umber">Phom dáng</dt>
                  <dd className="m-0 mt-0.5 text-ink">{fitLabel(item.fit)}</dd>
                </div>
              )}
              {formalityLabel(item.formality) && (
                <div>
                  <dt className="text-xs text-umber">Độ trang trọng</dt>
                  <dd className="m-0 mt-0.5 text-ink">{formalityLabel(item.formality)}</dd>
                </div>
              )}
              {weatherWeightLabel(item.weatherWeight) && (
                <div>
                  <dt className="text-xs text-umber">Độ dày thời tiết</dt>
                  <dd className="m-0 mt-0.5 text-ink">{weatherWeightLabel(item.weatherWeight)}</dd>
                </div>
              )}
            </dl>

            {/* Colors */}
            {item.colors.length > 0 && (
              <div className="mb-5 space-y-2">
                <p className="m-0 text-xs font-medium uppercase tracking-wider text-umber">
                  Màu sắc
                </p>
                <div className="flex flex-wrap gap-2">
                  {item.colors.map((code) => (
                    <span
                      key={code}
                      className="inline-flex items-center gap-2 rounded-full border border-sand bg-surface px-3 py-1.5 text-xs text-ink"
                    >
                      <span
                        className="h-3 w-3 rounded-full border border-ink/15"
                        style={{ backgroundColor: colorSwatch(code) }}
                        aria-hidden="true"
                      />
                      {colorLabel(code)}
                    </span>
                  ))}
                </div>
              </div>
            )}

            {/* Occasions & Tags */}
            {(item.occasions.length > 0 || item.styleTags.length > 0 || item.details.length > 0) && (
              <div className="space-y-4">
                {item.occasions.length > 0 && (
                  <div className="space-y-2">
                    <p className="m-0 text-xs font-medium uppercase tracking-wider text-umber">
                      Dịp mặc
                    </p>
                    <div className="flex flex-wrap gap-2">
                      {item.occasions.map((occ) => (
                        <span
                          key={occ}
                          className="rounded-full border border-sand bg-surface px-3 py-1 text-xs text-ink"
                        >
                          {occasionLabel(occ)}
                        </span>
                      ))}
                    </div>
                  </div>
                )}

                {item.styleTags.length > 0 && (
                  <div className="space-y-2">
                    <p className="m-0 text-xs font-medium uppercase tracking-wider text-umber">
                      Phong cách
                    </p>
                    <div className="flex flex-wrap gap-2">
                      {item.styleTags.map((tag) => (
                        <span
                          key={tag}
                          className="rounded-full border border-sand bg-stone px-3 py-1 text-xs text-umber"
                        >
                          {tag}
                        </span>
                      ))}
                    </div>
                  </div>
                )}

                {item.details.length > 0 && (
                  <div className="space-y-2">
                    <p className="m-0 text-xs font-medium uppercase tracking-wider text-umber">
                      Chi tiết
                    </p>
                    <div className="flex flex-wrap gap-2">
                      {item.details.map((detail) => (
                        <span
                          key={detail}
                          className="rounded-full border border-sand bg-surface px-3 py-1 text-xs text-umber"
                        >
                          {detail}
                        </span>
                      ))}
                    </div>
                  </div>
                )}
              </div>
            )}

            {(onEdit || onDelete) && (
              <div className="mt-6 border-t border-sand pt-5">
                <AnimatePresence mode="wait" initial={false}>
                  {!confirmingDelete ? (
                    <motion.div
                      key="actions"
                      initial={prefersReduced ? false : { opacity: 0, y: 4 }}
                      animate={{ opacity: 1, y: 0 }}
                      exit={prefersReduced ? undefined : { opacity: 0, y: -4 }}
                      transition={{ duration: 0.16 }}
                      className="flex flex-wrap items-center justify-between gap-3"
                    >
                      {onEdit && (
                        <button
                          type="button"
                          onClick={() => onEdit(item)}
                          disabled={mutatingDelete}
                          className="btn-secondary !min-h-[44px] !px-4 text-sm"
                        >
                          <Pencil className="h-4 w-4" aria-hidden="true" />
                          Sửa thông tin
                        </button>
                      )}

                      {onDelete && (
                        <button
                          type="button"
                          onClick={() => setConfirmingDelete(true)}
                          disabled={mutatingDelete}
                          className="inline-flex min-h-[44px] items-center gap-2 rounded-full px-4 text-sm font-medium text-umber transition-colors hover:bg-danger-bg hover:text-danger active:scale-[0.97] cursor-pointer disabled:opacity-55"
                        >
                          <Trash2 className="h-4 w-4" aria-hidden="true" />
                          Xóa món
                        </button>
                      )}
                    </motion.div>
                  ) : (
                    <motion.div
                      key="confirm"
                      initial={prefersReduced ? false : { opacity: 0, y: 4 }}
                      animate={{ opacity: 1, y: 0 }}
                      exit={prefersReduced ? undefined : { opacity: 0, y: -4 }}
                      transition={{ duration: 0.16 }}
                      className="space-y-3 rounded-2xl border border-danger/25 bg-danger-bg p-4"
                    >
                      <p className="m-0 text-sm font-medium text-danger">
                        Xóa món này khỏi tủ đồ?
                      </p>
                      <p className="m-0 text-xs text-umber">
                        Món đồ sẽ bị xóa khỏi tủ và không thể khôi phục.
                      </p>
                      <div className="flex items-center gap-2.5">
                        <button
                          type="button"
                          onClick={() => void onDelete?.(item)}
                          disabled={mutatingDelete}
                          className="inline-flex min-h-[44px] items-center justify-center gap-2 rounded-full bg-danger px-4 text-xs font-medium text-surface active:scale-[0.97] cursor-pointer disabled:opacity-60"
                        >
                          {mutatingDelete && (
                            <Loader2 className="h-3.5 w-3.5 animate-spin" aria-hidden="true" />
                          )}
                          {mutatingDelete ? 'Đang xóa…' : 'Xác nhận xóa'}
                        </button>
                        <button
                          type="button"
                          onClick={() => setConfirmingDelete(false)}
                          disabled={mutatingDelete}
                          className="btn-secondary !min-h-[44px] !px-4 text-xs"
                        >
                          Hủy
                        </button>
                      </div>
                    </motion.div>
                  )}
                </AnimatePresence>
              </div>
            )}
          </motion.div>
        </div>
      )}
    </AnimatePresence>
  );
}
