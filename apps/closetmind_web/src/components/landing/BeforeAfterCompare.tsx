import { useRef, useState, type KeyboardEvent, type PointerEvent } from 'react';
import { ChevronsLeftRight } from 'lucide-react';

export function BeforeAfterCompare() {
  const [pos, setPos] = useState(50);
  const containerRef = useRef<HTMLDivElement>(null);

  const updateFromClientX = (clientX: number) => {
    const rect = containerRef.current?.getBoundingClientRect();
    if (!rect || rect.width <= 0) return;
    const pct = ((clientX - rect.left) / rect.width) * 100;
    setPos(Math.max(0, Math.min(100, pct)));
  };

  const handlePointerDown = (e: PointerEvent<HTMLDivElement>) => {
    e.currentTarget.setPointerCapture(e.pointerId);
    updateFromClientX(e.clientX);
  };

  const handlePointerMove = (e: PointerEvent<HTMLDivElement>) => {
    if (!e.currentTarget.hasPointerCapture(e.pointerId) && e.buttons === 0) return;
    updateFromClientX(e.clientX);
  };

  const handleKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === 'ArrowLeft') {
      e.preventDefault();
      setPos((prev) => Math.max(0, prev - 5));
    } else if (e.key === 'ArrowRight') {
      e.preventDefault();
      setPos((prev) => Math.min(100, prev + 5));
    } else if (e.key === 'Home') {
      e.preventDefault();
      setPos(0);
    } else if (e.key === 'End') {
      e.preventDefault();
      setPos(100);
    }
  };

  return (
    <div
      ref={containerRef}
      role="slider"
      tabIndex={0}
      aria-label="So sánh trước và sau khi thử đồ AI"
      aria-valuemin={0}
      aria-valuemax={100}
      aria-valuenow={Math.round(pos)}
      onPointerDown={handlePointerDown}
      onPointerMove={handlePointerMove}
      onKeyDown={handleKeyDown}
      className="relative aspect-[4/5] w-full max-w-[560px] cursor-ew-resize touch-none select-none overflow-hidden rounded-[28px] border border-sand bg-stone focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-terra-ink"
    >
      <img
        src="/assets/studio/after.png"
        alt="Ảnh người mẫu sau khi mặc thử trang phục bằng AI"
        draggable={false}
        className="absolute inset-0 h-full w-full object-cover"
      />
      <img
        src="/assets/studio/before.png"
        alt="Ảnh người mẫu trước khi thử trang phục"
        draggable={false}
        className="absolute inset-0 h-full w-full object-cover"
        style={{ clipPath: `inset(0 ${100 - pos}% 0 0)` }}
      />

      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-y-0 w-px bg-surface shadow-[0_0_0_1px_rgba(24,23,21,0.08)]"
        style={{ left: `${pos}%` }}
      >
        <div className="absolute left-1/2 top-1/2 flex h-11 w-11 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full border border-sand bg-surface text-ink shadow-md">
          <ChevronsLeftRight className="h-4 w-4" aria-hidden="true" />
        </div>
      </div>

      <span className="pointer-events-none absolute bottom-4 left-4 rounded-full border border-sand bg-surface/95 px-3.5 py-1.5 text-xs font-medium text-ink shadow-xs">
        Trước khi thử
      </span>
      <span className="pointer-events-none absolute bottom-4 right-4 rounded-full border border-terra/25 bg-terra-wash/95 px-3.5 py-1.5 text-xs font-medium text-terra-ink shadow-xs">
        Sau khi mặc thử AI
      </span>
    </div>
  );
}
