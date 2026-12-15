import { motion, useReducedMotion } from 'motion/react';
import { Plus, RotateCcw, Sparkles } from 'lucide-react';
import { Link } from 'react-router-dom';
import type { MissingItemAlert } from '../../data/fashionAiModels';
import { categoryLabel } from '../../data/wardrobeCatalog';

export function AiUnderstoodBar({
  items,
  className = '',
}: {
  items: readonly string[];
  className?: string;
}) {
  const prefersReduced = useReducedMotion();
  if (items.length === 0) return null;

  return (
    <motion.div
      initial={prefersReduced ? false : { opacity: 0, y: 6 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{ duration: 0.2, ease: [0.23, 1, 0.32, 1] }}
      className={`rounded-2xl border border-sage/25 bg-sage-mist px-4 py-3 ${className}`}
    >
      <div className="flex flex-wrap items-center gap-2">
        <span className="inline-flex items-center gap-1.5 text-xs font-semibold text-sage">
          <Sparkles className="h-3.5 w-3.5 shrink-0" aria-hidden="true" />
          <span>AI đã hiểu:</span>
        </span>
        <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0">
          {items.map((chip) => (
            <li
              key={chip}
              className="rounded-full border border-sage/25 bg-surface px-2.5 py-0.5 text-xs font-medium text-ink"
            >
              {chip}
            </li>
          ))}
        </ul>
      </div>
    </motion.div>
  );
}

export function MissingItemsCard({
  items,
  className = '',
}: {
  items: readonly MissingItemAlert[];
  className?: string;
}) {
  const prefersReduced = useReducedMotion();
  if (items.length === 0) return null;

  return (
    <motion.section
      initial={prefersReduced ? false : { opacity: 0, y: 6 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{ duration: 0.22, ease: [0.23, 1, 0.32, 1] }}
      aria-label="Gợi ý bổ sung tủ đồ"
      className={`rounded-2xl border border-terra/25 bg-terra-wash/80 p-4 ${className}`}
    >
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <p className="m-0 text-xs font-semibold tracking-wide text-terra-ink uppercase">
            Gợi ý món còn thiếu
          </p>
          <p className="mt-0.5 mb-0 text-xs text-umber">
            Bổ sung thêm các món dưới đây giúp bộ đồ hài hòa và đa dạng hơn.
          </p>
        </div>
        <Link
          to="/app/closet"
          className="btn-secondary !min-h-[44px] !px-3.5 !py-2 text-xs"
        >
          <Plus className="h-3.5 w-3.5" aria-hidden="true" />
          <span>Thêm vào tủ</span>
        </Link>
      </div>

      <ul className="mt-3 mb-0 list-none space-y-2 p-0">
        {items.map((item, idx) => (
          <li
            key={`${item.targetCategory}_${idx}`}
            className="flex flex-col gap-0.5 rounded-xl border border-terra/15 bg-surface px-3 py-2 text-xs sm:flex-row sm:items-baseline sm:gap-2"
          >
            <span className="shrink-0 font-semibold text-ink">
              {categoryLabel(item.targetCategory)}
            </span>
            <span className="text-umber">{item.reason}</span>
          </li>
        ))}
      </ul>
    </motion.section>
  );
}

export function ExhaustedRotationBanner({
  message,
  onReset,
  busy = false,
  className = '',
}: {
  message?: string | null;
  onReset: () => void;
  busy?: boolean;
  className?: string;
}) {
  return (
    <div
      className={`flex flex-col items-start justify-between gap-3 rounded-2xl border border-sand bg-surface p-4 sm:flex-row sm:items-center ${className}`}
    >
      <div className="space-y-0.5">
        <p className="m-0 text-sm font-semibold text-ink">
          Đã xem hết các bộ phối phù hợp
        </p>
        <p className="m-0 text-xs text-umber">
          {message?.trim() ||
            'Bạn đã lướt qua toàn bộ phương án đẹp nhất cho lựa chọn hiện tại.'}
        </p>
      </div>
      <button
        type="button"
        disabled={busy}
        onClick={onReset}
        className="btn-secondary shrink-0 !min-h-[44px]"
      >
        <RotateCcw className="h-4 w-4" aria-hidden="true" />
        <span>Xem lại từ đầu</span>
      </button>
    </div>
  );
}
