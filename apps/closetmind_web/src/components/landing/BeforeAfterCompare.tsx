import { useEffect, useRef, useState, type KeyboardEvent, type PointerEvent } from 'react';
import { ChevronsLeftRight } from 'lucide-react';
import { useInView, useReducedMotion } from 'motion/react';

export function BeforeAfterCompare() {
  const [pos, setPos] = useState(50);
  const [hasInteracted, setHasInteracted] = useState(false);
  const containerRef = useRef<HTMLDivElement>(null);
  const prefersReduced = useReducedMotion();
  const isInView = useInView(containerRef, { once: true, amount: 0.45 });

  // Gentle one-time welcome sweep on first scroll into view
  useEffect(() => {
    if (!isInView || hasInteracted || prefersReduced) return;

    let rafId = 0;
    const start = performance.now();
    const duration = 1150;

    const tick = (now: number) => {
      const elapsed = now - start;
      const t = Math.min(1, elapsed / duration);
      // Smooth sine wave: 50 -> 34 -> 58 -> 50
      const offset = Math.sin(t * Math.PI * 2) * (1 - t) * 18;
      setPos(50 - offset);
      if (t < 1) {
        rafId = requestAnimationFrame(tick);
      } else {
        setPos(50);
      }
    };

    const timeout = window.setTimeout(() => {
      rafId = requestAnimationFrame(tick);
    }, 220);

    return () => {
      window.clearTimeout(timeout);
      if (rafId) cancelAnimationFrame(rafId);
    };
  }, [isInView, hasInteracted, prefersReduced]);

  const updateFromClientX = (clientX: number) => {
    const rect = containerRef.current?.getBoundingClientRect();
    if (!rect || rect.width <= 0) return;
    const pct = ((clientX - rect.left) / rect.width) * 100;
    setPos(Math.max(0, Math.min(100, pct)));
  };

  const handlePointerDown = (e: PointerEvent<HTMLDivElement>) => {
    setHasInteracted(true);
    e.currentTarget.setPointerCapture(e.pointerId);
    updateFromClientX(e.clientX);
  };

  const handlePointerMove = (e: PointerEvent<HTMLDivElement>) => {
    if (!e.currentTarget.hasPointerCapture(e.pointerId) && e.buttons === 0) return;
    updateFromClientX(e.clientX);
  };

  const handleKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
    setHasInteracted(true);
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

  const showBeforeLabel = pos > 18;
  const showAfterLabel = pos < 82;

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
      className="group relative aspect-[4/5] w-full max-w-[540px] cursor-ew-resize touch-none select-none overflow-hidden rounded-[24px] border border-champagne/20 bg-studio-elevated focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-brass"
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

      {/* Hairline Champagne-Brass Divider */}
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-y-0 w-px bg-champagne/90 shadow-[0_0_12px_rgba(232,223,209,0.65)]"
        style={{ left: `${pos}%` }}
      >
        <div className="absolute left-1/2 top-1/2 flex h-11 w-11 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full border border-champagne/60 bg-studio/90 text-alabaster shadow-lg backdrop-blur-md transition-transform duration-150 ease-[cubic-bezier(0.23,1,0.32,1)] group-hover:scale-110 group-active:scale-95">
          <ChevronsLeftRight className="h-4 w-4" aria-hidden="true" />
        </div>
      </div>

      <span
        className={`pointer-events-none absolute bottom-4 left-4 rounded-full border border-champagne/20 bg-studio/80 px-3.5 py-1.5 text-xs font-medium text-alabaster backdrop-blur-md transition-opacity duration-150 ${
          showBeforeLabel ? 'opacity-100' : 'opacity-0'
        }`}
      >
        Trước khi thử
      </span>
      <span
        className={`pointer-events-none absolute bottom-4 right-4 rounded-full border border-brass/35 bg-studio/85 px-3.5 py-1.5 text-xs font-medium text-champagne backdrop-blur-md transition-opacity duration-150 ${
          showAfterLabel ? 'opacity-100' : 'opacity-0'
        }`}
      >
        Sau khi mặc thử AI
      </span>
    </div>
  );
}
