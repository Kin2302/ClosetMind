import { Component, Suspense, lazy, useEffect, useState, type ReactNode } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { Sparkles, Sun } from 'lucide-react';
import { HERO_OUTFITS, type HeroOutfit } from './heroOutfits';

const LazyHero3DCanvas = lazy(() => import('./Hero3DCanvas'));

function supportsWebGL(): boolean {
  if (typeof document === 'undefined') return false;
  try {
    const canvas = document.createElement('canvas');
    return Boolean(canvas.getContext('webgl2') || canvas.getContext('webgl'));
  } catch {
    return false;
  }
}

class CanvasErrorBoundary extends Component<
  { fallback: ReactNode; children: ReactNode },
  { hasError: boolean }
> {
  state = { hasError: false };

  static getDerivedStateFromError(): { hasError: boolean } {
    return { hasError: true };
  }

  render() {
    if (this.state.hasError) {
      return this.props.fallback;
    }
    return this.props.children;
  }
}

function Hero2DFallbackStage({
  activeOutfit,
  prefersReduced,
}: {
  activeOutfit: HeroOutfit;
  prefersReduced: boolean;
}) {
  return (
    <div className="relative flex h-full w-full items-center justify-center overflow-hidden">
      <AnimatePresence mode="wait">
        <motion.img
          key={activeOutfit.id}
          src={activeOutfit.modelImage}
          alt={`Người mẫu mặc ${activeOutfit.title}`}
          initial={
            prefersReduced
              ? { opacity: 0.7 }
              : { opacity: 0.5, clipPath: 'inset(0 0 100% 0)' }
          }
          animate={{ opacity: 1, clipPath: 'inset(0 0 0% 0)' }}
          exit={prefersReduced ? { opacity: 0 } : { opacity: 0.35 }}
          transition={{ duration: prefersReduced ? 0.15 : 0.65, ease: [0.22, 1, 0.36, 1] }}
          className="h-full max-h-[470px] w-auto object-contain drop-shadow-[0_20px_30px_rgba(28,25,23,0.16)]"
        />
      </AnimatePresence>
    </div>
  );
}

export function Hero3DStage() {
  const prefersReduced = Boolean(useReducedMotion());
  const [activeIndex, setActiveIndex] = useState(0);
  const [transformNonce, setTransformNonce] = useState(0);
  const [hoveredId, setHoveredId] = useState<string | null>(null);
  const [hasInteracted, setHasInteracted] = useState(false);
  const [canUseWebGL, setCanUseWebGL] = useState(false);

  useEffect(() => {
    setCanUseWebGL(supportsWebGL());
  }, []);

  const activeOutfit = HERO_OUTFITS[activeIndex] ?? HERO_OUTFITS[0];
  const hoveredOutfit = hoveredId
    ? HERO_OUTFITS.find((o) => o.id === hoveredId) ?? null
    : null;

  const handleSelectOutfit = (index: number) => {
    setActiveIndex(index);
    setTransformNonce((n) => n + 1);
    setHasInteracted(true);
  };

  const fallbackNode = (
    <Hero2DFallbackStage activeOutfit={activeOutfit} prefersReduced={prefersReduced} />
  );

  return (
    <div className="flex flex-col items-center">
      {/* 3D Interactive Magic Stage Viewport */}
      <div className="relative h-[400px] w-full sm:h-[470px] lg:h-[520px]">
        {/* Warm Radial Atelier Backdrop Glow */}
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-6 rounded-full bg-[radial-gradient(circle_at_50%_58%,rgba(198,125,75,0.18)_0%,rgba(237,231,220,0.65)_48%,rgba(247,244,238,0)_76%)]"
        />

        {/* Subtle Hover Label */}
        {hoveredOutfit && (
          <div className="pointer-events-none absolute left-2 top-2 z-10 rounded-full border border-terra/30 bg-surface/95 px-3.5 py-1.5 text-xs font-medium text-terra-ink shadow-xs">
            Triệu hồi: {hoveredOutfit.cardTitle}
          </div>
        )}

        {/* Discoverability Hint */}
        {!hasInteracted && !hoveredOutfit && (
          <div className="pointer-events-none absolute right-2 top-2 z-10 inline-flex items-center gap-1.5 rounded-full border border-sand bg-surface/95 px-3.5 py-1.5 text-xs font-medium text-umber shadow-xs">
            <Sparkles className="h-3.5 w-3.5 text-terra" aria-hidden="true" />
            <span>Chạm lá bài phép để nàng tiên thay đồ</span>
          </div>
        )}

        {/* 3D Canvas or Graceful Fallback */}
        {canUseWebGL && !prefersReduced ? (
          <CanvasErrorBoundary fallback={fallbackNode}>
            <Suspense fallback={fallbackNode}>
              <LazyHero3DCanvas
                activeIndex={activeIndex}
                transformNonce={transformNonce}
                onSelectOutfit={handleSelectOutfit}
                onHoverOutfit={setHoveredId}
              />
            </Suspense>
          </CanvasErrorBoundary>
        ) : (
          fallbackNode
        )}
      </div>

      {/* Dynamic Weather & Outfit Summary Pill */}
      <div className="mt-3 flex max-w-full flex-wrap items-center justify-center gap-2 rounded-full border border-sand bg-surface/95 px-4 py-2 text-xs font-medium text-ink shadow-xs">
        <Sun className="h-3.5 w-3.5 shrink-0 text-terra-ink" aria-hidden="true" />
        <span>{activeOutfit.weatherLabel}</span>
        <span className="text-sand" aria-hidden="true">
          ·
        </span>
        <span className="truncate text-umber">{activeOutfit.title}</span>
      </div>

      {/* 3 Quick-Switch Magic Card Chips (44px touch targets) */}
      <div
        role="tablist"
        aria-label="Chọn lá bài phép biến hình"
        className="mt-3 flex flex-wrap items-center justify-center gap-2"
      >
        {HERO_OUTFITS.map((outfit, index) => {
          const isSelected = index === activeIndex;
          return (
            <button
              key={outfit.id}
              type="button"
              role="tab"
              aria-selected={isSelected}
              onClick={() => handleSelectOutfit(index)}
              className={`inline-flex min-h-[44px] items-center gap-2 rounded-full border pl-1.5 pr-3.5 text-xs font-medium transition-colors cursor-pointer ${
                isSelected
                  ? 'border-espresso bg-espresso text-alabaster'
                  : 'border-sand bg-surface text-ink hover:bg-stone'
              }`}
            >
              <img
                src={outfit.cardImage}
                alt=""
                aria-hidden="true"
                className="h-7 w-7 rounded-full border border-sand/60 bg-stone object-cover object-top"
              />
              <span>
                {outfit.romanNumeral} · {outfit.shortLabel}
              </span>
            </button>
          );
        })}
      </div>
    </div>
  );
}
