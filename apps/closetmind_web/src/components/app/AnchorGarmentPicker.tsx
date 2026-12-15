import { useMemo, useState } from 'react';
import { Check, Pin, Search, X } from 'lucide-react';
import type { GarmentItem } from '../../data/sampleGarments';
import { resolveGarmentImageUrl } from '../../data/wardrobeRepo';
import { categoryLabel } from '../../data/wardrobeCatalog';

const MAX_ANCHORS = 2;

export function AnchorGarmentPicker({
  items,
  selectedIds,
  onChange,
  compact = false,
  label = 'Ghim món muốn mặc (tối đa 2)',
}: {
  items: readonly GarmentItem[];
  selectedIds: readonly string[];
  onChange: (nextIds: string[]) => void;
  compact?: boolean;
  label?: string;
}) {
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState('');

  const eligible = useMemo(
    () =>
      items.filter(
        (item) => item.category !== 'unknown' && item.category !== 'accessory',
      ),
    [items],
  );
  const byId = useMemo(() => new Map(items.map((item) => [item.id, item])), [items]);
  const selectedItems = useMemo(
    () => selectedIds.map((id) => byId.get(id)).filter((x): x is GarmentItem => Boolean(x)),
    [selectedIds, byId],
  );

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return eligible;
    return eligible.filter((item) => item.name.toLowerCase().includes(q));
  }, [eligible, query]);

  const toggleId = (id: string) => {
    if (selectedIds.includes(id)) {
      onChange(selectedIds.filter((entry) => entry !== id));
      return;
    }
    const next = [...selectedIds];
    if (next.length >= MAX_ANCHORS) {
      next.shift();
    }
    next.push(id);
    onChange(next);
  };

  return (
    <div className="space-y-2">
      {!compact && <p className="m-0 text-sm font-medium text-ink">{label}</p>}

      <div className="flex flex-wrap items-center gap-1.5">
        {selectedItems.map((item) => {
          const thumb = resolveGarmentImageUrl(item);
          return (
            <span
              key={item.id}
              className="inline-flex min-h-[36px] items-center gap-1.5 rounded-full border border-terra/40 bg-terra-wash px-2.5 py-1 text-xs font-medium text-terra-ink"
            >
              {thumb && (
                <img
                  src={thumb}
                  alt=""
                  className="h-5 w-5 rounded-full object-cover"
                />
              )}
              <span className="max-w-[140px] truncate">{item.name}</span>
              <button
                type="button"
                onClick={() => onChange(selectedIds.filter((id) => id !== item.id))}
                aria-label={`Bỏ ghim ${item.name}`}
                className="ml-0.5 flex h-5 w-5 items-center justify-center rounded-full hover:bg-surface/70 cursor-pointer"
              >
                <X className="h-3 w-3" aria-hidden="true" />
              </button>
            </span>
          );
        })}

        <button
          type="button"
          disabled={eligible.length === 0}
          onClick={() => setOpen((v) => !v)}
          className="inline-flex min-h-[44px] items-center gap-1.5 rounded-full border border-sand bg-surface px-3.5 text-xs font-medium text-ink transition-colors hover:bg-stone disabled:opacity-50 cursor-pointer"
        >
          <Pin className="h-3.5 w-3.5 text-terra-ink" aria-hidden="true" />
          <span>
            {selectedItems.length === 0
              ? compact
                ? 'Ghim món'
                : 'Chọn món ghim'
              : `Đổi món (${selectedItems.length}/${MAX_ANCHORS})`}
          </span>
        </button>
      </div>

      {open && (
        <div className="rounded-2xl border border-sand bg-surface p-3 shadow-sm space-y-2.5">
          <div className="flex items-center gap-2">
            <div className="relative flex-1">
              <Search
                className="pointer-events-none absolute top-1/2 left-3 h-4 w-4 -translate-y-1/2 text-umber"
                aria-hidden="true"
              />
              <input
                type="text"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Tìm theo tên món đồ..."
                className="min-h-[44px] w-full rounded-xl border border-sand bg-alabaster pl-9 pr-3 text-sm text-ink placeholder:text-umber"
              />
            </div>
            <button
              type="button"
              onClick={() => setOpen(false)}
              className="min-h-[44px] rounded-xl border border-sand bg-stone px-3 text-xs font-medium text-ink hover:bg-sand/60 cursor-pointer"
            >
              Xong
            </button>
          </div>

          <div className="max-h-52 space-y-1.5 overflow-y-auto pr-1">
            {filtered.length === 0 ? (
              <p className="m-0 py-3 text-center text-xs text-umber">
                Không tìm thấy món phù hợp.
              </p>
            ) : (
              filtered.map((item) => {
                const picked = selectedIds.includes(item.id);
                const thumb = resolveGarmentImageUrl(item);
                return (
                  <button
                    key={item.id}
                    type="button"
                    onClick={() => toggleId(item.id)}
                    aria-pressed={picked}
                    className={`flex min-h-[48px] w-full items-center gap-2.5 rounded-xl border px-2.5 py-1.5 text-left transition-colors cursor-pointer ${
                      picked
                        ? 'border-terra bg-terra-wash'
                        : 'border-sand bg-alabaster/70 hover:bg-stone/60'
                    }`}
                  >
                    <div className="h-9 w-9 shrink-0 overflow-hidden rounded-lg border border-sand bg-stone">
                      {thumb && (
                        <img
                          src={thumb}
                          alt=""
                          className="h-full w-full object-cover"
                        />
                      )}
                    </div>
                    <div className="min-w-0 flex-1">
                      <p className="m-0 truncate text-xs font-medium text-ink">
                        {item.name}
                      </p>
                      <p className="m-0 text-[11px] text-umber">
                        {categoryLabel(item.category)}
                      </p>
                    </div>
                    {picked && (
                      <Check
                        className="h-4 w-4 shrink-0 text-terra-ink"
                        aria-hidden="true"
                      />
                    )}
                  </button>
                );
              })
            )}
          </div>
        </div>
      )}
    </div>
  );
}
