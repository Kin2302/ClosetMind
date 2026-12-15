import { Component, lazy, Suspense, useEffect, useState, type ReactNode } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { Sparkles } from 'lucide-react';

const StylistRobot3DCanvas = lazy(() => import('./StylistRobot3DCanvas'));

const DEFAULT_ROBOT_STEPS = [
  'Robot Stylist đang mở tủ kiểm tra các món đồ sẵn có…',
  'Đang đối chiếu thời tiết và gu phối của bạn…',
  'Đang lật sổ chọn những bộ đồ hài hòa, không trùng lặp…',
] as const;

class Robot3DErrorBoundary extends Component<
  { fallback: ReactNode; children: ReactNode },
  { hasError: boolean }
> {
  state = { hasError: false };
  static getDerivedStateFromError() {
    return { hasError: true };
  }
  render() {
    return this.state.hasError ? this.props.fallback : this.props.children;
  }
}

function StaticRobotFallback({ compact }: { compact: boolean }) {
  const [imgFailed, setImgFailed] = useState(false);
  if (imgFailed) {
    return (
      <div
        className={`flex items-center justify-center rounded-full border border-sand bg-cream text-terra-ink shadow-xs ${
          compact ? 'h-16 w-16' : 'h-24 w-24'
        }`}
      >
        <Sparkles className={compact ? 'h-7 w-7' : 'h-10 w-10'} aria-hidden="true" />
      </div>
    );
  }
  return (
    <img
      src="/assets/loading/stylist-robot.webp"
      alt="Robot Stylist AI đang mở tủ đồ và lật sổ phối trang phục"
      draggable={false}
      onError={() => setImgFailed(true)}
      className={`h-auto select-none object-contain drop-shadow-[0_10px_18px_rgba(38,32,27,0.08)] ${
        compact ? 'w-36' : 'w-48 sm:w-56'
      }`}
    />
  );
}

export function StylistRobotLoadingCard({
  label,
  steps,
  compact = false,
  className = '',
}: {
  label: string;
  steps?: readonly string[];
  compact?: boolean;
  className?: string;
}) {
  const prefersReduced = useReducedMotion();
  const [stepIndex, setStepIndex] = useState(0);

  const cycleSteps = steps && steps.length > 0 ? steps : [label, ...DEFAULT_ROBOT_STEPS];

  useEffect(() => {
    setStepIndex(0);
  }, [label]);

  useEffect(() => {
    if (prefersReduced || cycleSteps.length <= 1) return;
    const timer = window.setInterval(() => {
      setStepIndex((prev) => (prev + 1) % cycleSteps.length);
    }, 2400);
    return () => window.clearInterval(timer);
  }, [prefersReduced, cycleSteps.length]);

  const activeText = prefersReduced ? label : (cycleSteps[stepIndex] ?? label);
  const staticFallback = <StaticRobotFallback compact={compact} />;

  return (
    <div
      role="status"
      aria-live="polite"
      className={`relative flex flex-col items-center justify-center overflow-hidden rounded-3xl border border-sand bg-surface text-center shadow-xs ${
        compact ? 'px-4 py-4' : 'px-6 py-7 sm:px-8 sm:py-9'
      } ${className}`}
    >
      {/* Warm studio radial backdrop */}
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-0"
        style={{
          background:
            'radial-gradient(circle at 50% 42%, rgba(232, 198, 138, 0.18) 0%, rgba(250, 247, 242, 0) 68%)',
        }}
      />

      {/* Live 3D Robot Stylist + Opening Oak Wardrobe Stage */}
      <div
        className={`relative z-10 flex w-full items-center justify-center ${
          compact ? 'mb-2 h-[142px]' : 'mb-3 h-[196px] sm:h-[224px]'
        }`}
      >
        {prefersReduced ? (
          staticFallback
        ) : (
          <Robot3DErrorBoundary fallback={staticFallback}>
            <Suspense fallback={staticFallback}>
              <StylistRobot3DCanvas compact={compact} />
            </Suspense>
          </Robot3DErrorBoundary>
        )}
      </div>

      {/* Cycling story caption */}
      <div className="relative z-10 min-h-[1.5rem] max-w-md px-2">
        <AnimatePresence mode="wait" initial={false}>
          <motion.p
            key={activeText}
            initial={prefersReduced ? false : { opacity: 0, y: 4 }}
            animate={{ opacity: 1, y: 0 }}
            exit={prefersReduced ? undefined : { opacity: 0, y: -4 }}
            transition={{ duration: 0.22, ease: [0.23, 1, 0.32, 1] }}
            className={`m-0 font-medium text-ink ${
              compact ? 'text-xs leading-relaxed' : 'text-sm leading-relaxed'
            }`}
          >
            {activeText}
          </motion.p>
        </AnimatePresence>
      </div>

      {/* Subtle warm progress track */}
      <div
        aria-hidden="true"
        className={`relative z-10 mt-3 overflow-hidden rounded-full bg-stone ${
          compact ? 'h-1 w-32' : 'h-1.5 w-44'
        }`}
      >
        <motion.div
          animate={prefersReduced ? { x: '0%' } : { x: ['-65%', '125%'] }}
          transition={
            prefersReduced ? undefined : { duration: 1.9, repeat: Infinity, ease: 'easeInOut' }
          }
          className="h-full w-1/2 rounded-full bg-gradient-to-r from-amber-300/40 via-terra to-amber-300/40"
        />
      </div>
    </div>
  );
}
