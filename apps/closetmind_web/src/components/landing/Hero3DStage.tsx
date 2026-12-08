import { Component, Suspense, lazy, useEffect, useState, type ReactNode } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { Sun } from 'lucide-react';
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
          transition={{ duration: prefersReduced ? 0.15 : 0.65, ease: [0.23, 1, 0.32, 1] }}
          className="h-full max-h-[450px] w-auto object-contain drop-shadow-[0_24px_36px_rgba(0,0,0,0.48)]"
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
    <div className="relative flex flex-col">
      {/* Dramatic Dark Espresso Studio Showcase Frame */}
      <div className="relative overflow-hidden rounded-[24px] border border-brass/25 bg-studio shadow-[0_28px_72px_-20px_rgba(22,20,18,0.42)]">
        {/* Overhead Warm Studio Spotlight & Hairline Accent */}
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-0 bg-[radial-gradient(ellipse_70%_58%_at_50%_18%,rgba(232,223,209,0.16)_0%,rgba(198,125,75,0.09)_42%,rgba(22,20,18,0)_76%)]"
        />
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-x-10 top-0 h-px bg-gradient-to-r from-transparent via-brass/45 to-transparent"
        />

        {/* Top Translucent Glass Metadata Bar */}
        <div className="relative z-10 flex items-center justify-between gap-3 px-5 pt-4">
          <div className="inline-flex max-w-full items-center gap-2 rounded-full border border-champagne/20 bg-studio-elevated/80 px-3.5 py-1.5 text-xs text-champagne backdrop-blur-md">
            <Sun className="h-3.5 w-3.5 shrink-0 text-brass" aria-hidden="true" />
            <span className="shrink-0 whitespace-nowrap font-medium tabular-nums">
              {activeOutfit.weatherLabel}
            </span>
            <span className="shrink-0 text-champagne/40" aria-hidden="true">
              ·
            </span>
            <span className="truncate text-champagne/80">{activeOutfit.title}</span>
          </div>

          {hoveredOutfit ? (
            <span className="hidden text-xs font-medium text-brass sm:inline">
              Đang xem: {hoveredOutfit.cardTitle}
            </span>
          ) : !hasInteracted ? (
            <span className="hidden text-xs text-champagne/65 sm:inline">
              Chọn thẻ trang phục để đổi bộ trên sân khấu 3D
            </span>
          ) : null}
        </div>

        {/* 3D Interactive Stage Viewport */}
        <div className="relative h-[380px] w-full sm:h-[440px] lg:h-[470px]">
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

        {/* Sleek Bottom Selector Rail with Shared Spring Indicator */}
        <div className="relative z-10 border-t border-champagne/10 bg-studio-elevated/75 px-4 py-3 backdrop-blur-md">
          <div
            role="tablist"
            aria-label="Chọn bộ trang phục trình diễn"
            className="flex flex-wrap items-center justify-center gap-1.5"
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
                  className={`relative inline-flex min-h-[44px] items-center gap-2 rounded-full pl-1.5 pr-4 text-xs font-medium transition-colors duration-150 cursor-pointer active:scale-[0.97] ${
                    isSelected
                      ? 'text-ink'
                      : 'text-champagne/80 hover:text-alabaster'
                  }`}
                >
                  {isSelected && (
                    <motion.span
                      layoutId="hero-outfit-pill"
                      transition={{ type: 'spring', stiffness: 400, damping: 32 }}
                      className="absolute inset-0 rounded-full bg-alabaster"
                      aria-hidden="true"
                    />
                  )}
                  <img
                    src={outfit.cardImage}
                    alt=""
                    aria-hidden="true"
                    className="relative z-10 h-7 w-7 rounded-full border border-brass/30 bg-studio object-cover object-top"
                  />
                  <span className="relative z-10">
                    {outfit.romanNumeral} · {outfit.shortLabel}
                  </span>
                </button>
              );
            })}
          </div>
        </div>
      </div>
    </div>
  );
}
