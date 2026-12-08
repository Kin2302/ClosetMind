import { useEffect, useState } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { CollapsiblePanel, ShimmerCta } from '../motion/AtelierMotion';
import { ChevronDown, Heart, Loader2, Search, Sparkles, X } from 'lucide-react';
import type { GarmentItem } from '../../data/sampleGarments';
import { colorLabel, colorSwatch, OCCASION_LABELS } from '../../data/wardrobeCatalog';
import {
  formatVietnameseDayLabel,
  GENDER_PREFERENCE_LABELS,
  GENDER_PREFERENCE_ORDER,
  MAX_AVOIDED_ITEMS,
  MAX_PREFERRED_COLORS,
  NO_WEATHER_CITY_ID,
  PLANNER_CITIES,
  PLANNER_OCCASIONS,
  STYLE_PRESET_ORDER,
  STYLE_PRESETS,
  toDateKey,
  VALID_STYLE_MEMORY_COLORS,
  type GenderPreferenceKey,
  type PlannerOccasion,
  type StyleMemory,
  type StylePresetKey,
} from '../../data/plannerModels';
import { AnchorGarmentPicker } from './AnchorGarmentPicker';

export interface PlannerDayOverride {
  occasion: PlannerOccasion;
  note: string;
  anchorItemIds?: string[];
}

export function PlannerConfigDrawer({
  open,
  onClose,
  dayCount,
  onDayCountChange,
  occasion,
  onOccasionChange,
  note,
  onNoteChange,
  dayOverrides,
  onDayOverrideChange,
  memory,
  onSelectCity,
  onSelectPreset,
  onSelectGenderPreference,
  onTogglePreferredColor,
  onRemoveLikedOutfit,
  onToggleAvoidedItem,
  itemsById,
  wardrobeItems,
  canMakeOutfit,
  isGenerating,
  onGenerate,
}: {
  open: boolean;
  onClose: () => void;
  dayCount: number;
  onDayCountChange: (count: number) => void;
  occasion: PlannerOccasion;
  onOccasionChange: (occ: PlannerOccasion) => void;
  note: string;
  onNoteChange: (val: string) => void;
  dayOverrides?: readonly PlannerDayOverride[];
  onDayOverrideChange?: (index: number, patch: Partial<PlannerDayOverride>) => void;
  memory: StyleMemory;
  onSelectCity: (cityId: string) => void;
  onSelectPreset: (preset: StylePresetKey) => void;
  onSelectGenderPreference?: (gender: GenderPreferenceKey) => void;
  onTogglePreferredColor: (color: string) => void;
  onRemoveLikedOutfit: (itemIds: readonly string[]) => void;
  onToggleAvoidedItem: (itemId: string) => void;
  itemsById: ReadonlyMap<string, GarmentItem>;
  wardrobeItems: readonly GarmentItem[];
  canMakeOutfit: boolean;
  isGenerating: boolean;
  onGenerate: () => void;
}) {
  const prefersReduced = useReducedMotion();
  const [memoryExpanded, setMemoryExpanded] = useState(false);
  const [perDayExpanded, setPerDayExpanded] = useState(false);
  const [avoidSearch, setAvoidSearch] = useState('');

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && !isGenerating) onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, isGenerating, onClose]);

  const avoidedSet = new Set(memory.avoidedItemIds);

  return (
    <AnimatePresence>
      {open && (
        <div
          className="fixed inset-0 z-50 flex justify-end"
          role="dialog"
          aria-modal="true"
          aria-labelledby="planner-config-title"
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
                  Tùy chỉnh lịch tuần
                </p>
                <h2
                  id="planner-config-title"
                  className="mt-0.5 mb-0 font-serif text-xl font-medium text-ink"
                >
                  Thiết lập & Gu thời trang
                </h2>
              </div>
              <button
                type="button"
                onClick={() => {
                  if (!isGenerating) onClose();
                }}
                aria-label="Đóng bảng tùy chỉnh"
                className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-surface text-ink transition-colors hover:bg-stone cursor-pointer"
              >
                <X className="h-5 w-5" aria-hidden="true" />
              </button>
            </div>

            {/* Scrollable Form Body */}
            <div className="flex-1 space-y-6 overflow-y-auto overscroll-contain px-6 py-5">
              {/* Day count */}
              <div>
                <p className="mt-0 mb-2 text-sm font-medium text-ink">Số ngày cần phối</p>
                <div className="flex flex-wrap gap-2">
                  {[3, 4, 5, 6, 7].map((n) => {
                    const selected = dayCount === n;
                    return (
                      <button
                        key={n}
                        type="button"
                        onClick={() => onDayCountChange(n)}
                        aria-pressed={selected}
                        className={`relative min-h-[44px] rounded-full border px-4 text-sm font-medium transition-colors cursor-pointer active:scale-[0.97] ${
                          selected
                            ? 'border-espresso text-alabaster'
                            : 'border-sand bg-surface text-umber hover:text-ink'
                        }`}
                      >
                        {selected && (
                          <motion.span
                            layoutId="planner-config-days-pill"
                            transition={
                              prefersReduced
                                ? { duration: 0 }
                                : { type: 'spring', stiffness: 420, damping: 32 }
                            }
                            aria-hidden="true"
                            className="absolute inset-0 rounded-full bg-espresso"
                          />
                        )}
                        <span className="relative z-10">{n} ngày</span>
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* Occasion */}
              <div>
                <p className="mt-0 mb-2 text-sm font-medium text-ink">Dịp mặc chính</p>
                <div className="flex flex-wrap gap-2">
                  {PLANNER_OCCASIONS.map((key) => (
                    <button
                      key={key}
                      type="button"
                      onClick={() => onOccasionChange(key)}
                      aria-pressed={occasion === key}
                      className={`min-h-[44px] rounded-full border px-4 text-sm font-medium transition-colors cursor-pointer ${
                        occasion === key
                          ? 'border-espresso bg-espresso text-alabaster'
                          : 'border-sand bg-surface text-umber hover:text-ink'
                      }`}
                    >
                      {OCCASION_LABELS[key] ?? key}
                    </button>
                  ))}
                </div>
              </div>

              {/* Weather City */}
              <div>
                <label
                  htmlFor="planner-city-select"
                  className="mb-2 block text-sm font-medium text-ink"
                >
                  Thành phố xem thời tiết
                </label>
                <select
                  id="planner-city-select"
                  value={memory.cityId}
                  onChange={(e) => onSelectCity(e.target.value)}
                  className="min-h-[44px] w-full rounded-xl border border-sand bg-surface px-3.5 text-base text-ink"
                >
                  {PLANNER_CITIES.map((city) => (
                    <option key={city.id} value={city.id}>
                      {city.label}
                    </option>
                  ))}
                  <option value={NO_WEATHER_CITY_ID}>Không dùng thời tiết</option>
                </select>
              </div>

              {/* Gender Preference */}
              {onSelectGenderPreference && (
                <div>
                  <p className="mt-0 mb-2 text-sm font-medium text-ink">Gu giới tính</p>
                  <div className="flex flex-wrap gap-2">
                    {GENDER_PREFERENCE_ORDER.map((key) => {
                      const active = memory.genderPreference === key;
                      return (
                        <button
                          key={key}
                          type="button"
                          onClick={() => onSelectGenderPreference(key)}
                          aria-pressed={active}
                          className={`relative min-h-[44px] rounded-full border px-4 text-sm font-medium transition-colors cursor-pointer active:scale-[0.97] ${
                            active
                              ? 'border-espresso text-alabaster'
                              : 'border-sand bg-surface text-umber hover:text-ink'
                          }`}
                        >
                          {active && (
                            <motion.span
                              layoutId="planner-config-gender-pill"
                              transition={
                                prefersReduced
                                  ? { duration: 0 }
                                  : { type: 'spring', stiffness: 420, damping: 32 }
                              }
                              aria-hidden="true"
                              className="absolute inset-0 rounded-full bg-espresso"
                            />
                          )}
                          <span className="relative z-10">{GENDER_PREFERENCE_LABELS[key]}</span>
                        </button>
                      );
                    })}
                  </div>
                </div>
              )}

              {/* Style Preset */}
              <div>
                <p className="mt-0 mb-2 text-sm font-medium text-ink">Gu phối đồ</p>
                <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                  {STYLE_PRESET_ORDER.map((presetKey) => {
                    const active = memory.stylePreset === presetKey;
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

              {/* Optional Note */}
              <div>
                <label
                  htmlFor="planner-note-input"
                  className="mb-2 block text-sm font-medium text-ink"
                >
                  Ghi chú thêm cho AI (tùy chọn)
                </label>
                <input
                  id="planner-note-input"
                  type="text"
                  maxLength={120}
                  value={note}
                  onChange={(e) => onNoteChange(e.target.value)}
                  placeholder="Ví dụ: ưu tiên đồ gọn nhẹ dễ di chuyển"
                  className="min-h-[44px] w-full rounded-xl border border-sand bg-surface px-3.5 text-base text-ink placeholder:text-umber"
                />
              </div>

              {/* Per-day occasion & note customization */}
              {dayOverrides && onDayOverrideChange && (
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

                  <CollapsiblePanel open={perDayExpanded}>
                    <div className="space-y-3 border-t border-sand px-4 py-4">
                      {Array.from({ length: dayCount }, (_, i) => {
                        const d = new Date();
                        d.setDate(d.getDate() + i);
                        const dayMeta = formatVietnameseDayLabel(toDateKey(d));
                        const current = dayOverrides[i] ?? { occasion, note };
                        return (
                          <div
                            key={i}
                            className="space-y-2 rounded-xl border border-sand/80 bg-alabaster p-3"
                          >
                            <div className="flex flex-wrap items-center justify-between gap-2">
                              <span className="text-xs font-semibold text-ink">
                                {dayMeta.fullWeekday}, {dayMeta.shortDate}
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
                              placeholder="Ghi chú riêng cho ngày này (tùy chọn)"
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
                  </CollapsiblePanel>
                </div>
              )}

              {/* Collapsible Style Memory Section */}
              <div className="rounded-2xl border border-sand bg-surface">
                <button
                  type="button"
                  onClick={() => setMemoryExpanded((v) => !v)}
                  aria-expanded={memoryExpanded}
                  className="flex min-h-[48px] w-full items-center justify-between px-4 py-3 text-left text-sm font-medium text-ink cursor-pointer"
                >
                  <span>Gu thời trang AI đã nhớ</span>
                  <ChevronDown
                    className={`h-4 w-4 text-umber transition-transform ${
                      memoryExpanded ? 'rotate-180' : ''
                    }`}
                    aria-hidden="true"
                  />
                </button>

                <CollapsiblePanel open={memoryExpanded}>
                  <div className="space-y-5 border-t border-sand px-4 py-4">
                    {/* Preferred Colors */}
                    <div>
                      <div className="mb-2 flex items-center justify-between">
                        <span className="text-xs font-medium text-umber">
                          Màu sắc ưu tiên
                        </span>
                        <span className="text-xs text-umber tabular-nums">
                          {memory.preferredColors.length}/{MAX_PREFERRED_COLORS}
                        </span>
                      </div>
                      <div className="flex flex-wrap gap-1.5">
                        {VALID_STYLE_MEMORY_COLORS.map((colorCode) => {
                          const selected = memory.preferredColors.includes(colorCode);
                          return (
                            <button
                              key={colorCode}
                              type="button"
                              onClick={() => onTogglePreferredColor(colorCode)}
                              aria-pressed={selected}
                              className={`inline-flex min-h-[44px] items-center gap-1.5 rounded-full border px-3 text-xs font-medium transition-colors cursor-pointer ${
                                selected
                                  ? 'border-espresso bg-espresso text-alabaster'
                                  : 'border-sand bg-alabaster text-ink hover:bg-stone'
                              }`}
                            >
                              <span
                                className="h-3 w-3 rounded-full border border-ink/20"
                                style={{ backgroundColor: colorSwatch(colorCode) }}
                                aria-hidden="true"
                              />
                              <span>{colorLabel(colorCode)}</span>
                            </button>
                          );
                        })}
                      </div>
                    </div>

                    {/* Liked Outfits */}
                    <div>
                      <p className="mt-0 mb-2 text-xs font-medium text-umber">
                        Bộ đồ đã thả tim ({memory.likedOutfits.length})
                      </p>
                      {memory.likedOutfits.length === 0 ? (
                        <p className="m-0 text-xs text-umber">
                          Bấm nút trái tim trên trang ngày để AI nhớ bộ bạn ưng ý.
                        </p>
                      ) : (
                        <ul className="m-0 list-none space-y-2 p-0">
                          {memory.likedOutfits.map((ids) => {
                            const key = [...ids].sort().join('|');
                            const names = ids
                              .map((id) => itemsById.get(id)?.name ?? 'Món đã xóa')
                              .join(' + ');
                            return (
                              <li
                                key={key}
                                className="flex items-center justify-between gap-2 rounded-xl border border-sand bg-alabaster px-3 py-2 text-xs"
                              >
                                <span className="flex items-center gap-1.5 text-ink">
                                  <Heart
                                    className="h-3.5 w-3.5 shrink-0 fill-current text-terra-ink"
                                    aria-hidden="true"
                                  />
                                  <span className="line-clamp-2">{names}</span>
                                </span>
                                <button
                                  type="button"
                                  onClick={() => onRemoveLikedOutfit(ids)}
                                  aria-label="Xóa bộ yêu thích này"
                                  className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full text-umber hover:bg-stone hover:text-ink cursor-pointer"
                                >
                                  <X className="h-3.5 w-3.5" aria-hidden="true" />
                                </button>
                              </li>
                            );
                          })}
                        </ul>
                      )}
                    </div>

                    {/* Avoided Items */}
                    <div>
                      <div className="mb-2 flex items-center justify-between">
                        <span className="text-xs font-medium text-umber">
                          Món tạm hạn chế gợi ý
                        </span>
                        <span className="text-xs text-umber tabular-nums">
                          {memory.avoidedItemIds.length}/{MAX_AVOIDED_ITEMS}
                        </span>
                      </div>
                      {wardrobeItems.length === 0 ? (
                        <p className="m-0 text-xs text-umber">Chưa có món nào trong tủ.</p>
                      ) : (
                        <div className="space-y-2">
                          <div className="relative">
                            <Search
                              className="pointer-events-none absolute top-1/2 left-3 h-3.5 w-3.5 -translate-y-1/2 text-umber"
                              aria-hidden="true"
                            />
                            <input
                              type="search"
                              value={avoidSearch}
                              onChange={(e) => setAvoidSearch(e.target.value)}
                              placeholder="Tìm nhanh tên món trong tủ…"
                              aria-label="Tìm món tạm hạn chế gợi ý"
                              className="min-h-[40px] w-full rounded-xl border border-sand bg-alabaster pl-8 pr-3 text-xs text-ink placeholder:text-umber"
                            />
                          </div>
                          <div className="flex max-h-56 flex-wrap gap-1.5 overflow-y-auto pr-1">
                            {wardrobeItems
                              .filter((item) => {
                                const q = avoidSearch.trim().toLowerCase();
                                return !q || item.name.toLowerCase().includes(q);
                              })
                              .map((item) => {
                                const avoided = avoidedSet.has(item.id);
                                return (
                                  <button
                                    key={item.id}
                                    type="button"
                                    onClick={() => onToggleAvoidedItem(item.id)}
                                    aria-pressed={avoided}
                                    className={`min-h-[44px] rounded-full border px-3 text-xs transition-colors cursor-pointer ${
                                      avoided
                                        ? 'border-terra/40 bg-terra-wash text-terra-ink'
                                        : 'border-sand bg-alabaster text-umber hover:text-ink'
                                    }`}
                                  >
                                    {avoided ? `Đang tránh: ${item.name}` : item.name}
                                  </button>
                                );
                              })}
                          </div>
                        </div>
                      )}
                    </div>
                  </div>
                </CollapsiblePanel>
              </div>
            </div>

            {/* Sticky Footer */}
            <div className="border-t border-sand bg-surface px-6 py-4">
              {!canMakeOutfit && (
                <p className="mt-0 mb-2.5 text-xs text-terra-ink">
                  Tủ đồ cần ít nhất Áo + Quần/Chân váy (hoặc Váy liền + Giày) để tạo lịch.
                </p>
              )}
              <ShimmerCta
                onClick={onGenerate}
                disabled={isGenerating || !canMakeOutfit}
                className="w-full !min-h-[48px]"
              >
                {isGenerating ? (
                  <>
                    <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                    <span>Stylist AI đang phối lịch…</span>
                  </>
                ) : (
                  <>
                    <Sparkles className="h-4 w-4" aria-hidden="true" />
                    <span>Nhờ AI phối lịch mới</span>
                  </>
                )}
              </ShimmerCta>
            </div>
          </motion.div>
        </div>
      )}
    </AnimatePresence>
  );
}
