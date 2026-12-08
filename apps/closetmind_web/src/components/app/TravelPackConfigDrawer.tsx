import { useEffect, useState } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { ChevronDown, Compass, Loader2, MapPin, X } from 'lucide-react';
import type { GarmentItem } from '../../data/sampleGarments';
import { OCCASION_LABELS } from '../../data/wardrobeCatalog';
import {
  formatVietnameseDayLabel,
  parseDateKey,
  PLANNER_OCCASIONS,
  STYLE_PRESET_ORDER,
  STYLE_PRESETS,
  toDateKey,
  type PlannerOccasion,
  type StylePresetKey,
} from '../../data/plannerModels';
import {
  MAX_PACKING_CONCEPTS,
  PACKING_MODE_LABELS,
  PACKING_MODE_ORDER,
  POPULAR_TRAVEL_DESTINATIONS,
  TRAVEL_CONCEPT_PRESETS,
  type PackingModeKey,
} from '../../data/packingModels';
import { AnchorGarmentPicker } from './AnchorGarmentPicker';
import type { PlannerDayOverride } from './PlannerConfigDrawer';

export function TravelPackConfigDrawer({
  open,
  onClose,
  destination,
  onDestinationChange,
  startDate,
  onStartDateChange,
  dayCount,
  onDayCountChange,
  packingMode,
  onPackingModeChange,
  defaultOccasion,
  onDefaultOccasionChange,
  dayOverrides,
  onDayOverrideChange,
  concepts,
  onToggleConcept,
  userNeeds,
  onUserNeedsChange,
  stylePreset,
  onSelectPreset,
  wardrobeItems,
  canMakeOutfit,
  isGenerating,
  onGenerate,
}: {
  open: boolean;
  onClose: () => void;
  destination: string;
  onDestinationChange: (val: string) => void;
  startDate: string;
  onStartDateChange: (dateKey: string) => void;
  dayCount: number;
  onDayCountChange: (count: number) => void;
  packingMode: PackingModeKey;
  onPackingModeChange: (mode: PackingModeKey) => void;
  defaultOccasion: PlannerOccasion;
  onDefaultOccasionChange: (occ: PlannerOccasion) => void;
  dayOverrides: readonly PlannerDayOverride[];
  onDayOverrideChange: (index: number, patch: Partial<PlannerDayOverride>) => void;
  concepts: readonly string[];
  onToggleConcept: (concept: string) => void;
  userNeeds: string;
  onUserNeedsChange: (val: string) => void;
  stylePreset: StylePresetKey;
  onSelectPreset: (preset: StylePresetKey) => void;
  wardrobeItems: readonly GarmentItem[];
  canMakeOutfit: boolean;
  isGenerating: boolean;
  onGenerate: () => void;
}) {
  const prefersReduced = useReducedMotion();
  const [perDayExpanded, setPerDayExpanded] = useState(false);

  const now = new Date();
  const todayLocal = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const todayKey = toDateKey(todayLocal);
  const maxLocal = new Date(
    todayLocal.getFullYear(),
    todayLocal.getMonth(),
    todayLocal.getDate() + 365,
  );
  const maxDateKey = toDateKey(maxLocal);
  const parsedStart = parseDateKey(startDate) ?? todayLocal;
  const diffDays = Math.round(
    (parsedStart.getTime() - todayLocal.getTime()) / (1000 * 60 * 60 * 24),
  );
  const isFarFuture = diffDays > 14;

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && !isGenerating) onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, isGenerating, onClose]);

  const canSubmit = canMakeOutfit && destination.trim().length >= 2;

  return (
    <AnimatePresence>
      {open && (
        <div
          className="fixed inset-0 z-50 flex justify-end"
          role="dialog"
          aria-modal="true"
          aria-labelledby="travel-pack-config-title"
        >
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: prefersReduced ? 0 : 0.18 }}
            onClick={() => {
              if (!isGenerating) onClose();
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
            className="relative z-10 flex h-full w-full max-w-[480px] flex-col border-l border-sand bg-alabaster text-ink shadow-2xl"
          >
            {/* Header */}
            <div className="flex items-center justify-between gap-4 border-b border-sand px-6 py-4">
              <div>
                <p className="m-0 text-xs font-medium tracking-[0.14em] text-terra-ink uppercase">
                  AI Agent Du lịch
                </p>
                <h2
                  id="travel-pack-config-title"
                  className="mt-0.5 mb-0 font-serif text-xl font-medium text-ink"
                >
                  Thiết lập Vali Du lịch
                </h2>
              </div>
              <button
                type="button"
                onClick={() => {
                  if (!isGenerating) onClose();
                }}
                aria-label="Đóng bảng xếp vali"
                className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-surface text-ink transition-colors hover:bg-stone cursor-pointer"
              >
                <X className="h-5 w-5" aria-hidden="true" />
              </button>
            </div>

            {/* Form Body */}
            <div className="flex-1 space-y-6 overflow-y-auto overscroll-contain px-6 py-5">
              {/* Destination */}
              <div>
                <label
                  htmlFor="travel-destination-input"
                  className="mb-2 block text-sm font-medium text-ink"
                >
                  Bạn sắp đi đâu?
                </label>
                <div className="relative">
                  <MapPin
                    className="pointer-events-none absolute top-1/2 left-3.5 h-4 w-4 -translate-y-1/2 text-terra-ink"
                    aria-hidden="true"
                  />
                  <input
                    id="travel-destination-input"
                    type="text"
                    maxLength={120}
                    value={destination}
                    onChange={(e) => onDestinationChange(e.target.value)}
                    placeholder="VD: Đà Lạt, Hội An, Sa Pa, Tokyo..."
                    className="min-h-[44px] w-full rounded-xl border border-sand bg-surface pl-10 pr-3.5 text-base text-ink placeholder:text-umber"
                  />
                </div>
                <div className="mt-2.5 flex flex-wrap gap-1.5">
                  {POPULAR_TRAVEL_DESTINATIONS.map((city) => {
                    const active =
                      destination.trim().toLowerCase() === city.toLowerCase();
                    return (
                      <button
                        key={city}
                        type="button"
                        onClick={() => onDestinationChange(city)}
                        className={`min-h-[38px] rounded-full border px-3 text-xs font-medium transition-colors cursor-pointer ${
                          active
                            ? 'border-espresso bg-espresso text-alabaster'
                            : 'border-sand bg-surface text-umber hover:text-ink'
                        }`}
                      >
                        {city}
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* Departure Date & Trip length */}
              <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
                <div>
                  <label
                    htmlFor="travel-start-date-input"
                    className="mb-2 block text-sm font-medium text-ink"
                  >
                    Ngày khởi hành
                  </label>
                  <input
                    id="travel-start-date-input"
                    type="date"
                    min={todayKey}
                    max={maxDateKey}
                    value={startDate}
                    onChange={(e) => {
                      const val = e.target.value;
                      if (parseDateKey(val)) onStartDateChange(val);
                    }}
                    className="min-h-[44px] w-full rounded-xl border border-sand bg-surface px-3.5 text-sm text-ink"
                  />
                </div>

                <div>
                  <p className="mt-0 mb-2 text-sm font-medium text-ink">Số ngày chuyến đi</p>
                  <div className="flex flex-wrap gap-1.5">
                    {[3, 4, 5, 6, 7].map((n) => (
                      <button
                        key={n}
                        type="button"
                        onClick={() => onDayCountChange(n)}
                        aria-pressed={dayCount === n}
                        className={`min-h-[44px] rounded-full border px-3.5 text-sm font-medium transition-colors cursor-pointer ${
                          dayCount === n
                            ? 'border-espresso bg-espresso text-alabaster'
                            : 'border-sand bg-surface text-umber hover:text-ink'
                        }`}
                      >
                        {n} ngày
                      </button>
                    ))}
                  </div>
                </div>
              </div>
              {isFarFuture && (
                <p className="m-0 rounded-xl border border-terra/25 bg-terra-wash px-3.5 py-2 text-xs text-terra-ink">
                  Chuyến đi xa &gt;14 ngày · AI tự phối theo khí hậu theo mùa.
                </p>
              )}

              {/* Packing Mode */}
              <div>
                <p className="mt-0 mb-2 text-sm font-medium text-ink">Chế độ xếp vali</p>
                <div className="flex flex-wrap gap-2">
                  {PACKING_MODE_ORDER.map((modeKey) => {
                    const active = packingMode === modeKey;
                    return (
                      <button
                        key={modeKey}
                        type="button"
                        onClick={() => onPackingModeChange(modeKey)}
                        aria-pressed={active}
                        className={`min-h-[44px] rounded-full border px-3.5 text-xs font-medium transition-colors cursor-pointer ${
                          active
                            ? 'border-espresso bg-espresso text-alabaster'
                            : 'border-sand bg-surface text-umber hover:text-ink'
                        }`}
                      >
                        {PACKING_MODE_LABELS[modeKey]}
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* Concepts */}
              <div>
                <div className="mb-2 flex items-center justify-between">
                  <span className="text-sm font-medium text-ink">
                    Concept chuyến đi (chọn tối đa {MAX_PACKING_CONCEPTS})
                  </span>
                  <span className="text-xs text-umber tabular-nums">
                    {concepts.length}/{MAX_PACKING_CONCEPTS}
                  </span>
                </div>
                <div className="flex flex-wrap gap-2">
                  {TRAVEL_CONCEPT_PRESETS.map((concept) => {
                    const selected = concepts.includes(concept);
                    return (
                      <button
                        key={concept}
                        type="button"
                        onClick={() => onToggleConcept(concept)}
                        aria-pressed={selected}
                        className={`min-h-[44px] rounded-full border px-3.5 text-xs font-medium transition-colors cursor-pointer ${
                          selected
                            ? 'border-terra bg-terra-wash text-terra-ink'
                            : 'border-sand bg-surface text-umber hover:text-ink'
                        }`}
                      >
                        {concept}
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* User Needs */}
              <div>
                <label
                  htmlFor="travel-needs-input"
                  className="mb-2 block text-sm font-medium text-ink"
                >
                  Nhu cầu & lịch trình đặc biệt
                </label>
                <textarea
                  id="travel-needs-input"
                  rows={3}
                  maxLength={240}
                  value={userNeeds}
                  onChange={(e) => onUserNeedsChange(e.target.value)}
                  placeholder="VD: chụp ảnh quán cà phê gỗ vintage, có 1 buổi đi chùa cần kín đáo, ưu tiên giày đi bộ êm"
                  className="w-full rounded-xl border border-sand bg-surface px-3.5 py-2.5 text-sm leading-relaxed text-ink placeholder:text-umber"
                />
                <p className="mt-1 mb-0 text-right text-xs text-umber tabular-nums">
                  {userNeeds.length}/240
                </p>
              </div>

              {/* Default Occasion + Per-day customization */}
              <div className="space-y-3">
                <div>
                  <p className="mt-0 mb-2 text-sm font-medium text-ink">Hoạt động chính</p>
                  <div className="flex flex-wrap gap-2">
                    {PLANNER_OCCASIONS.map((key) => (
                      <button
                        key={key}
                        type="button"
                        onClick={() => onDefaultOccasionChange(key)}
                        aria-pressed={defaultOccasion === key}
                        className={`min-h-[44px] rounded-full border px-4 text-sm font-medium transition-colors cursor-pointer ${
                          defaultOccasion === key
                            ? 'border-espresso bg-espresso text-alabaster'
                            : 'border-sand bg-surface text-umber hover:text-ink'
                        }`}
                      >
                        {OCCASION_LABELS[key] ?? key}
                      </button>
                    ))}
                  </div>
                </div>

                <div className="rounded-2xl border border-sand bg-surface">
                  <button
                    type="button"
                    onClick={() => setPerDayExpanded((v) => !v)}
                    aria-expanded={perDayExpanded}
                    className="flex min-h-[48px] w-full items-center justify-between px-4 py-3 text-left text-sm font-medium text-ink cursor-pointer"
                  >
                    <span>Tùy chỉnh riêng từng ngày</span>
                    <ChevronDown
                      className={`h-4 w-4 text-umber transition-transform ${
                        perDayExpanded ? 'rotate-180' : ''
                      }`}
                      aria-hidden="true"
                    />
                  </button>

                  {perDayExpanded && (
                    <div className="space-y-3 border-t border-sand px-4 py-4">
                      {Array.from({ length: dayCount }, (_, i) => {
                        const d = new Date(
                          parsedStart.getFullYear(),
                          parsedStart.getMonth(),
                          parsedStart.getDate() + i,
                        );
                        const dayMeta = formatVietnameseDayLabel(toDateKey(d));
                        const current = dayOverrides[i] ?? {
                          occasion: defaultOccasion,
                          note: '',
                        };
                        return (
                          <div
                            key={i}
                            className="space-y-2 rounded-xl border border-sand/80 bg-alabaster p-3"
                          >
                            <div className="flex flex-wrap items-center justify-between gap-2">
                              <span className="text-xs font-semibold text-ink">
                                Ngày {i + 1} · {dayMeta.shortDate}
                              </span>
                              <div className="flex flex-wrap gap-1.5">
                                {PLANNER_OCCASIONS.map((occKey) => {
                                  const active = current.occasion === occKey;
                                  return (
                                    <button
                                      key={occKey}
                                      type="button"
                                      onClick={() =>
                                        onDayOverrideChange(i, { occasion: occKey })
                                      }
                                      aria-pressed={active}
                                      className={`min-h-[36px] rounded-full border px-2.5 text-xs font-medium transition-colors cursor-pointer ${
                                        active
                                          ? 'border-espresso bg-espresso text-alabaster'
                                          : 'border-sand bg-surface text-umber hover:text-ink'
                                      }`}
                                    >
                                      {OCCASION_LABELS[occKey] ?? occKey}
                                    </button>
                                  );
                                })}
                              </div>
                            </div>
                            <input
                              type="text"
                              maxLength={120}
                              value={current.note}
                              onChange={(e) =>
                                onDayOverrideChange(i, { note: e.target.value })
                              }
                              placeholder="Hoạt động riêng ngày này (VD: đi chùa, ăn tối)"
                              className="min-h-[40px] w-full rounded-lg border border-sand bg-surface px-3 text-xs text-ink placeholder:text-umber"
                            />
                            <AnchorGarmentPicker
                              items={wardrobeItems}
                              selectedIds={current.anchorItemIds ?? []}
                              compact
                              onChange={(anchorItemIds) =>
                                onDayOverrideChange(i, { anchorItemIds })
                              }
                            />
                          </div>
                        );
                      })}
                    </div>
                  )}
                </div>
              </div>

              {/* Style Preset */}
              <div>
                <p className="mt-0 mb-2 text-sm font-medium text-ink">Gu phối đồ</p>
                <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                  {STYLE_PRESET_ORDER.map((presetKey) => {
                    const active = stylePreset === presetKey;
                    return (
                      <button
                        key={presetKey}
                        type="button"
                        onClick={() => onSelectPreset(presetKey)}
                        aria-pressed={active}
                        className={`min-h-[44px] rounded-xl border px-3.5 py-2 text-left text-sm font-medium transition-colors cursor-pointer ${
                          active
                            ? 'border-terra bg-terra-wash text-terra-ink'
                            : 'border-sand bg-surface text-umber hover:text-ink'
                        }`}
                      >
                        {STYLE_PRESETS[presetKey]}
                      </button>
                    );
                  })}
                </div>
              </div>
            </div>

            {/* Sticky Footer */}
            <div className="border-t border-sand bg-surface px-6 py-4">
              {!canMakeOutfit && (
                <p className="mt-0 mb-2.5 text-xs text-terra-ink">
                  Tủ đồ cần ít nhất Áo + Quần/Chân váy (hoặc Váy liền + Giày) để xếp vali.
                </p>
              )}
              {canMakeOutfit && destination.trim().length < 2 && (
                <p className="mt-0 mb-2.5 text-xs text-umber">
                  Hãy nhập tên địa danh bạn muốn đi (tối thiểu 2 ký tự).
                </p>
              )}
              <button
                type="button"
                onClick={onGenerate}
                disabled={isGenerating || !canSubmit}
                className="btn-primary w-full !min-h-[48px]"
              >
                {isGenerating ? (
                  <>
                    <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                    <span>AI Agent đang tra cứu & xếp vali…</span>
                  </>
                ) : (
                  <>
                    <Compass className="h-4 w-4" aria-hidden="true" />
                    <span>Tạo Vali Du lịch AI</span>
                  </>
                )}
              </button>
            </div>
          </motion.div>
        </div>
      )}
    </AnimatePresence>
  );
}
