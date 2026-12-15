import { useEffect, useState } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import {
  BurstReactionButton,
  ShimmerCta,
} from '../motion/AtelierMotion';
import { StylistRobotLoadingCard } from './StoryLoadingStages';
import {
  AlertCircle,
  Check,
  Heart,
  Loader2,
  MapPin,
  Shirt,
  Sparkles,
  X,
} from 'lucide-react';
import { isExhaustedStatus, type MissingItemAlert } from '../../data/fashionAiModels';
import type { GarmentItem } from '../../data/sampleGarments';
import { resolveGarmentImageUrl } from '../../data/wardrobeRepo';
import { OCCASION_LABELS, occasionLabel } from '../../data/wardrobeCatalog';
import {
  cityLabel,
  extractMainOutfitIds,
  isOutfitLiked,
  PLANNER_OCCASIONS,
  sortOutfitGarments,
  type OutfitLook,
  type PlannerOccasion,
  type StyleMemory,
} from '../../data/plannerModels';
import {
  buildPreviewQuickOutfits,
  suggestQuickOutfits,
} from '../../lib/plannerService';
import { ApiClientError } from '../../lib/apiClient';
import { AnchorGarmentPicker } from './AnchorGarmentPicker';
import {
  AiUnderstoodBar,
  ExhaustedRotationBanner,
  MissingItemsCard,
} from './FashionAiFeedback';

function outfitKey(ids: readonly string[]): string {
  return [...new Set(ids)].sort().join('|');
}

export function QuickSuggestDrawer({
  open,
  onClose,
  isPreview,
  items,
  itemsById,
  memory,
  canMakeOutfit,
  hasWeeklyPlan,
  isMutating,
  onToggleLike,
  onMarkWorn,
  onSendToTryOn,
  onApplyToSelectedDay,
}: {
  open: boolean;
  onClose: () => void;
  isPreview: boolean;
  items: readonly GarmentItem[];
  itemsById: ReadonlyMap<string, GarmentItem>;
  memory: StyleMemory;
  canMakeOutfit: boolean;
  hasWeeklyPlan: boolean;
  isMutating: boolean;
  onToggleLike: (itemIds: readonly string[]) => void;
  onMarkWorn: (look: OutfitLook) => Promise<boolean>;
  onSendToTryOn: (itemIds: readonly string[]) => void;
  onApplyToSelectedDay: (look: OutfitLook) => Promise<void>;
}) {
  const prefersReduced = useReducedMotion();
  const [occasion, setOccasion] = useState<PlannerOccasion>('casual');
  const [anchorItemIds, setAnchorItemIds] = useState<string[]>([]);
  const [preferences, setPreferences] = useState('');
  const [outfits, setOutfits] = useState<OutfitLook[]>([]);
  const [excludedOutfits, setExcludedOutfits] = useState<string[][]>([]);
  const [understood, setUnderstood] = useState<string[]>([]);
  const [missingItems, setMissingItems] = useState<MissingItemAlert[]>([]);
  const [exhausted, setExhausted] = useState(false);
  const [wornKeys, setWornKeys] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && !busy) onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, busy, onClose]);

  const resetSessionResults = () => {
    setOutfits([]);
    setExcludedOutfits([]);
    setUnderstood([]);
    setMissingItems([]);
    setExhausted(false);
    setError(null);
    setNotice(null);
  };

  const handleSuggest = async (more: boolean) => {
    if (!canMakeOutfit) {
      setError('Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền.');
      return;
    }

    let nextExcluded = more ? excludedOutfits : [];
    if (more) {
      const additions: string[][] = [];
      for (const look of outfits) {
        const main = extractMainOutfitIds(look.itemIds, itemsById);
        if (!main) continue;
        const mainKey = outfitKey(main);
        const dup =
          nextExcluded.some((e) => outfitKey(e) === mainKey) ||
          additions.some((e) => outfitKey(e) === mainKey);
        if (!dup) additions.push(main);
      }
      nextExcluded = [...nextExcluded, ...additions].slice(-30);
    } else {
      setExhausted(false);
    }
    setExcludedOutfits(nextExcluded);

    if (isPreview) {
      const previewLooks = buildPreviewQuickOutfits(items, anchorItemIds);
      const previewUnderstood = [
        occasionLabel(occasion),
        ...(preferences.trim() ? [preferences.trim().slice(0, 40)] : []),
      ];
      if (more && nextExcluded.length > 0 && previewLooks.every((l) => nextExcluded.some((e) => outfitKey(e) === outfitKey(l.itemIds)))) {
        setExhausted(true);
        setOutfits([]);
        setUnderstood(previewUnderstood);
        setNotice(null);
        setError(null);
        return;
      }
      setOutfits(previewLooks);
      setUnderstood(previewUnderstood);
      setMissingItems([]);
      setExhausted(false);
      setNotice(
        previewLooks.length === 0
          ? 'Chưa tìm thấy bộ phù hợp trong chế độ xem thử.'
          : null,
      );
      setError(null);
      return;
    }

    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      const result = await suggestQuickOutfits({
        items,
        occasion,
        preferences,
        anchorItemIds,
        excludedOutfits: nextExcluded,
        styleMemory: memory,
      });
      setUnderstood(result.understood);
      setMissingItems(result.missingItems);
      const isExhausted =
        isExhaustedStatus(result.status) ||
        (result.outfits.length === 0 && nextExcluded.length > 0);

      if (isExhausted) {
        setExhausted(true);
        setOutfits([]);
        setNotice(result.notice);
      } else if (result.outfits.length === 0) {
        setExhausted(false);
        setOutfits([]);
        setNotice(
          result.notice ??
          'Không tìm thấy bộ phù hợp. Hãy thử đổi mong muốn hoặc món ghim.',
        );
      } else {
        setExhausted(false);
        setOutfits(result.outfits);
        setNotice(result.notice);
      }
    } catch (err) {
      setError(
        err instanceof ApiClientError
          ? err.message
          : 'Có lỗi xảy ra khi phối đồ. Vui lòng thử lại.',
      );
    } finally {
      setBusy(false);
    }
  };

  const handleMarkWornClick = async (look: OutfitLook) => {
    const key = outfitKey(look.itemIds);
    if (wornKeys.includes(key)) return;
    const ok = await onMarkWorn(look);
    if (ok) {
      setWornKeys((prev) => (prev.includes(key) ? prev : [...prev, key]));
    }
  };

  return (
    <AnimatePresence>
      {open && (
        <div
          className="fixed inset-0 z-50 flex justify-end"
          role="dialog"
          aria-modal="true"
          aria-labelledby="quick-suggest-title"
        >
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: prefersReduced ? 0 : 0.18 }}
            onClick={() => {
              if (!busy) onClose();
            }}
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
            className="relative z-10 flex h-full w-full max-w-[520px] flex-col border-l border-sand bg-alabaster text-ink shadow-2xl"
          >
            {/* Header */}
            <div className="flex items-center justify-between gap-4 border-b border-sand px-6 py-4">
              <div>
                <p className="m-0 text-xs font-medium tracking-[0.14em] text-terra-ink uppercase">
                  Stylist AI tức thì
                </p>
                <h2
                  id="quick-suggest-title"
                  className="mt-0.5 mb-0 font-serif text-xl font-medium text-ink"
                >
                  Phối nhanh hôm nay
                </h2>
              </div>
              <button
                type="button"
                onClick={() => {
                  if (!busy) onClose();
                }}
                aria-label="Đóng bảng phối nhanh"
                className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-surface text-ink transition-colors hover:bg-stone cursor-pointer"
              >
                <X className="h-5 w-5" aria-hidden="true" />
              </button>
            </div>

            {/* Body */}
            <div className="flex-1 space-y-5 overflow-y-auto overscroll-contain px-6 py-5">
              <div className="flex items-center gap-2 text-xs text-umber">
                <MapPin className="h-3.5 w-3.5 text-terra-ink" aria-hidden="true" />
                <span>Thời tiết đang dùng: {cityLabel(memory.cityId)}</span>
              </div>

              {/* Occasions */}
              <div>
                <p className="mt-0 mb-2 text-sm font-medium text-ink">Dịp mặc</p>
                <div className="flex flex-wrap gap-2">
                  {PLANNER_OCCASIONS.map((key) => {
                    const selected = occasion === key;
                    return (
                      <button
                        key={key}
                        type="button"
                        onClick={() => {
                          setOccasion(key);
                          resetSessionResults();
                        }}
                        aria-pressed={selected}
                        className={`relative min-h-[44px] rounded-full border px-3.5 text-xs font-medium transition-colors cursor-pointer active:scale-[0.97] ${selected
                          ? 'border-espresso text-alabaster'
                          : 'border-sand bg-surface text-umber hover:text-ink'
                          }`}
                      >
                        {selected && (
                          <motion.span
                            layoutId="quick-suggest-occasion-pill"
                            transition={
                              prefersReduced
                                ? { duration: 0 }
                                : { type: 'spring', stiffness: 420, damping: 32 }
                            }
                            aria-hidden="true"
                            className="absolute inset-0 rounded-full bg-espresso"
                          />
                        )}
                        <span className="relative z-10">{OCCASION_LABELS[key] ?? key}</span>
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* Anchor items */}
              <AnchorGarmentPicker
                items={items}
                selectedIds={anchorItemIds}
                onChange={(next) => {
                  setAnchorItemIds(next);
                  resetSessionResults();
                }}
              />

              {/* Preferences */}
              <div>
                <label
                  htmlFor="quick-preferences-input"
                  className="mb-1.5 block text-sm font-medium text-ink"
                >
                  Mong muốn riêng (không bắt buộc)
                </label>
                <textarea
                  id="quick-preferences-input"
                  value={preferences}
                  maxLength={500}
                  rows={2}
                  onChange={(e) => {
                    setPreferences(e.target.value);
                    resetSessionResults();
                  }}
                  placeholder="VD: trời nóng, tránh áo đen, ưu tiên phong cách gọn gàng..."
                  className="w-full rounded-xl border border-sand bg-surface px-3.5 py-2.5 text-sm text-ink placeholder:text-umber"
                />
              </div>

              {error && (
                <div
                  role="alert"
                  className="flex items-start gap-2 rounded-2xl border border-danger/25 bg-danger-bg px-3.5 py-2.5 text-xs text-danger"
                >
                  <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" aria-hidden="true" />
                  <span>{error}</span>
                </div>
              )}

              {notice && !error && !exhausted && (
                <p className="m-0 rounded-xl border border-terra/25 bg-terra-wash px-3.5 py-2.5 text-xs text-terra-ink">
                  {notice}
                </p>
              )}

              {!exhausted && (
                <ShimmerCta
                  disabled={busy}
                  onClick={() => void handleSuggest(outfits.length > 0)}
                  className="w-full justify-center !min-h-[48px]"
                >
                  {busy ? (
                    <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                  ) : (
                    <Sparkles className="h-4 w-4" aria-hidden="true" />
                  )}
                  <span>{outfits.length === 0 ? 'Phối cho tôi' : 'Gợi ý bộ khác'}</span>
                </ShimmerCta>
              )}

              {busy && (
                <StylistRobotLoadingCard
                  compact
                  label={
                    outfits.length === 0
                      ? 'Robot Stylist đang chọn bộ hợp thời tiết & tủ đồ của bạn…'
                      : 'Robot Stylist đang lật sổ tìm thêm gợi ý mới cho bạn…'
                  }
                />
              )}

              <AiUnderstoodBar items={understood} />

              {exhausted && (
                <ExhaustedRotationBanner
                  message={notice}
                  busy={busy}
                  onReset={() => void handleSuggest(false)}
                />
              )}

              {/* Results */}
              {outfits.length > 0 && (
                <div className="space-y-4 pt-2">
                  {outfits.map((look, idx) => {
                    const garments = sortOutfitGarments(look.itemIds, itemsById);
                    const liked = isOutfitLiked(memory, look.itemIds);
                    const worn = wornKeys.includes(outfitKey(look.itemIds));
                    return (
                      <motion.div
                        key={`${outfitKey(look.itemIds)}_${idx}`}
                        initial={prefersReduced ? false : { opacity: 0, y: 10 }}
                        animate={{ opacity: 1, y: 0 }}
                        transition={{
                          duration: prefersReduced ? 0.08 : 0.24,
                          delay: prefersReduced ? 0 : idx * 0.06,
                          ease: [0.23, 1, 0.32, 1],
                        }}
                        className="rounded-2xl border border-sand bg-surface p-4 space-y-3"
                      >
                        <div className="grid grid-cols-3 gap-2">
                          {garments.map((item) => {
                            const img = resolveGarmentImageUrl(item);
                            return (
                              <div
                                key={item.id}
                                className="rounded-xl border border-sand/80 bg-alabaster p-1.5 text-center"
                              >
                                <div className="aspect-square overflow-hidden rounded-lg bg-stone">
                                  {img ? (
                                    <img
                                      src={img}
                                      alt={item.name}
                                      className="h-full w-full object-contain"
                                    />
                                  ) : (
                                    <div className="flex h-full items-center justify-center text-umber">
                                      <Shirt className="h-5 w-5" aria-hidden="true" />
                                    </div>
                                  )}
                                </div>
                                <p className="mt-1 mb-0 truncate text-[11px] font-medium text-ink">
                                  {item.name}
                                </p>
                              </div>
                            );
                          })}
                        </div>

                        {look.explanation && (
                          <p className="m-0 text-xs leading-relaxed text-ink">
                            {look.explanation}
                          </p>
                        )}

                        {look.styleBadges.length > 0 && (
                          <div className="flex flex-wrap gap-1.5">
                            {look.styleBadges.map((badge) => (
                              <span
                                key={badge}
                                className="rounded-full border border-terra/30 bg-terra-wash px-2.5 py-0.5 text-[11px] font-medium text-terra-ink"
                              >
                                {badge}
                              </span>
                            ))}
                          </div>
                        )}

                        <div className="flex flex-wrap gap-2 pt-1">
                          <BurstReactionButton
                            active={liked}
                            onClick={() => onToggleLike(look.itemIds)}
                            className="btn-secondary !min-h-[44px] !px-3 text-xs"
                          >
                            <Heart
                              className={`h-3.5 w-3.5 ${liked ? 'fill-terra text-terra' : ''}`}
                              aria-hidden="true"
                            />
                            <span>{liked ? 'Bỏ thích' : 'Thích bộ này'}</span>
                          </BurstReactionButton>

                          <button
                            type="button"
                            disabled={worn || isMutating}
                            onClick={() => void handleMarkWornClick(look)}
                            className="btn-secondary !min-h-[44px] !px-3 text-xs disabled:opacity-60"
                          >
                            <Check className="h-3.5 w-3.5" aria-hidden="true" />
                            <span>{worn ? 'Đã ghi nhận' : 'Đã mặc hôm nay'}</span>
                          </button>

                          <button
                            type="button"
                            onClick={() => onSendToTryOn(look.itemIds)}
                            className="btn-secondary !min-h-[44px] !px-3 text-xs"
                          >
                            <Shirt className="h-3.5 w-3.5" aria-hidden="true" />
                            <span>Mặc thử AI</span>
                          </button>

                          {hasWeeklyPlan && (
                            <button
                              type="button"
                              onClick={() => {
                                void onApplyToSelectedDay(look).then(() => onClose());
                              }}
                              className="btn-ghost !min-h-[44px] !px-3 text-xs"
                            >
                              Dùng cho ngày đang chọn
                            </button>
                          )}
                        </div>
                      </motion.div>
                    );
                  })}
                </div>
              )}

              <MissingItemsCard items={missingItems} />
            </div>
          </motion.div>
        </div>
      )}
    </AnimatePresence>
  );
}
