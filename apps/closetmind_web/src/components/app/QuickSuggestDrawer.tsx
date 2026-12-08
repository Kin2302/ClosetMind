import { useEffect, useState } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import {
  AtelierScanBeam,
  BurstReactionButton,
  ShimmerCta,
} from '../motion/AtelierMotion';
import {
  AlertCircle,
  Check,
  Heart,
  Loader2,
  MapPin,
  Shirt,
  Sparkles,
  Wand2,
  X,
} from 'lucide-react';
import type { GarmentItem } from '../../data/sampleGarments';
import { resolveGarmentImageUrl } from '../../data/wardrobeRepo';
import { OCCASION_LABELS } from '../../data/wardrobeCatalog';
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
  analyzeQuickPreferences,
  buildPreviewQuickOutfits,
  suggestQuickOutfits,
  type PreferenceAnalysis,
} from '../../lib/plannerService';
import { ApiClientError } from '../../lib/apiClient';
import { AnchorGarmentPicker } from './AnchorGarmentPicker';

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
  const [analysis, setAnalysis] = useState<PreferenceAnalysis | null>(null);
  const [outfits, setOutfits] = useState<OutfitLook[]>([]);
  const [excludedOutfits, setExcludedOutfits] = useState<string[][]>([]);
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

  const hasText = preferences.trim().length > 0;
  const confirmed = analysis !== null && !analysis.needsClarification;

  const handleAnalyze = async () => {
    if (!canMakeOutfit) {
      setError('Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền + Giày.');
      return;
    }
    if (isPreview) {
      setAnalysis({
        status: 'ok',
        conditions: [preferences.trim()],
        softPreferences: '',
        issues: [],
        confirmationToken: 'preview-token',
        needsClarification: false,
      });
      setError(null);
      return;
    }

    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      const result = await analyzeQuickPreferences({
        items,
        occasion,
        preferences,
        anchorItemIds,
        styleMemory: memory,
      });
      setAnalysis(result);
    } catch (err) {
      setError(
        err instanceof ApiClientError
          ? err.message
          : 'Không thể phân tích mong muốn lúc này. Vui lòng thử lại.',
      );
    } finally {
      setBusy(false);
    }
  };

  const handleSuggest = async (more: boolean) => {
    if (!canMakeOutfit) {
      setError('Tủ chưa đủ nhóm: cần Áo + Quần/Chân váy hoặc Váy liền + Giày.');
      return;
    }
    if (hasText && !confirmed) return;

    let nextExcluded = excludedOutfits;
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
      setExcludedOutfits(nextExcluded);
    }

    if (isPreview) {
      const previewLooks = buildPreviewQuickOutfits(items, anchorItemIds);
      setOutfits(previewLooks);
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
        confirmationToken: hasText ? analysis?.confirmationToken : null,
        anchorItemIds,
        excludedOutfits: nextExcluded,
        styleMemory: memory,
      });
      if (result.outfits.length === 0) {
        setNotice(
          result.notice ??
            'Không còn bộ mới phù hợp. Hãy thử đổi mong muốn hoặc món ghim.',
        );
      } else {
        setOutfits(result.outfits);
        setNotice(result.notice);
      }
    } catch (err) {
      if (err instanceof ApiClientError) {
        if (err.statusCode === 409) setAnalysis(null);
        setError(err.message);
      } else {
        setError('Có lỗi xảy ra khi phối đồ. Vui lòng thử lại.');
      }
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
                          setAnalysis(null);
                        }}
                        aria-pressed={selected}
                        className={`relative min-h-[44px] rounded-full border px-3.5 text-xs font-medium transition-colors cursor-pointer active:scale-[0.97] ${
                          selected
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
                  setAnalysis(null);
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
                    setAnalysis(null);
                  }}
                  placeholder="VD: trời nóng, tránh áo đen, ưu tiên phong cách gọn gàng..."
                  className="w-full rounded-xl border border-sand bg-surface px-3.5 py-2.5 text-sm text-ink placeholder:text-umber"
                />
              </div>

              {analysis && (
                <div
                  className={`rounded-2xl border p-3.5 text-xs ${
                    analysis.needsClarification
                      ? 'border-crimson/30 bg-crimson-bg text-crimson'
                      : 'border-sage/30 bg-sage-mist text-ink'
                  }`}
                >
                  <p className="m-0 font-semibold">
                    {analysis.needsClarification
                      ? 'Cần làm rõ thêm mong muốn:'
                      : 'AI đã hiểu yêu cầu của bạn:'}
                  </p>
                  {(analysis.conditions.length > 0 || analysis.issues.length > 0) && (
                    <ul className="mt-1.5 mb-0 list-disc space-y-0.5 pl-4">
                      {[...analysis.conditions, ...analysis.issues].map((line, i) => (
                        <li key={i}>{line}</li>
                      ))}
                    </ul>
                  )}
                  {analysis.softPreferences && (
                    <p className="mt-1.5 mb-0 text-umber">
                      Gợi ý mềm: {analysis.softPreferences}
                    </p>
                  )}
                </div>
              )}

              {error && (
                <div
                  role="alert"
                  className="flex items-start gap-2 rounded-2xl border border-crimson/25 bg-crimson-bg px-3.5 py-2.5 text-xs text-crimson"
                >
                  <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" aria-hidden="true" />
                  <span>{error}</span>
                </div>
              )}

              {notice && !error && (
                <p className="m-0 rounded-xl border border-terra/25 bg-terra-wash px-3.5 py-2.5 text-xs text-terra-ink">
                  {notice}
                </p>
              )}

              {!hasText || confirmed ? (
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
              ) : (
                <ShimmerCta
                  disabled={busy}
                  onClick={() => void handleAnalyze()}
                  className="w-full justify-center !min-h-[48px]"
                >
                  {busy ? (
                    <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                  ) : (
                    <Wand2 className="h-4 w-4" aria-hidden="true" />
                  )}
                  <span>Phân tích mong muốn</span>
                </ShimmerCta>
              )}

              {busy && outfits.length === 0 && (
                <AtelierScanBeam
                  variant="card"
                  label="AI đang chọn bộ phối hợp thời tiết & tủ đồ của bạn…"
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
            </div>
          </motion.div>
        </div>
      )}
    </AnimatePresence>
  );
}
