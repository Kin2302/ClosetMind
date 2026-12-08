import {
  useEffect,
  useRef,
  useState,
  type MouseEvent as ReactMouseEvent,
  type ReactNode,
} from 'react';
import { Link, type LinkProps } from 'react-router-dom';
import {
  AnimatePresence,
  motion,
  useMotionTemplate,
  useMotionValue,
  useReducedMotion,
  useScroll,
  useSpring,
} from 'motion/react';

const ATELIER_EASE: [number, number, number, number] = [0.23, 1, 0.32, 1];

function useCanHoverFine(): boolean {
  const [fine, setFine] = useState(false);

  useEffect(() => {
    if (typeof window === 'undefined' || !window.matchMedia) return;
    const mq = window.matchMedia('(hover: hover) and (pointer: fine)');
    const update = () => setFine(mq.matches);
    update();
    mq.addEventListener?.('change', update);
    return () => mq.removeEventListener?.('change', update);
  }, []);

  return fine;
}

/**
 * Scroll progress hairline pinned under the sticky landing header.
 */
export function ScrollProgressRail({ className = '' }: { className?: string }) {
  const prefersReduced = useReducedMotion();
  const { scrollYProgress } = useScroll();
  const scaleX = useSpring(scrollYProgress, {
    stiffness: 240,
    damping: 32,
    restDelta: 0.001,
  });

  if (prefersReduced) return null;

  return (
    <motion.div
      aria-hidden="true"
      style={{ scaleX }}
      className={`pointer-events-none h-[2px] w-full origin-left bg-terra/85 ${className}`}
    />
  );
}

/**
 * Masked word-by-word editorial headline reveal (adapted from motion-primitives TextEffect).
 */
export function TextReveal({
  text,
  accentWord,
  className = '',
  delay = 0,
}: {
  text: string;
  accentWord?: string;
  className?: string;
  delay?: number;
}) {
  const prefersReduced = useReducedMotion();
  const words = text.split(' ');

  if (prefersReduced) {
    return (
      <span className={className}>
        {words.map((word, idx) => (
          <span key={`${word}-${idx}`}>
            {accentWord && word.toLowerCase().includes(accentWord.toLowerCase()) ? (
              <em className="italic text-terra-ink">{word}</em>
            ) : (
              word
            )}
            {idx < words.length - 1 ? ' ' : ''}
          </span>
        ))}
      </span>
    );
  }

  return (
    <span className={className}>
      {words.map((word, idx) => {
        const isAccent =
          Boolean(accentWord) && word.toLowerCase().includes(accentWord!.toLowerCase());
        return (
          <span
            key={`${word}-${idx}`}
            className="inline-block overflow-hidden py-[0.22em] -my-[0.22em] px-[0.04em] -mx-[0.04em] align-bottom"
          >
            <motion.span
              className="inline-block"
              initial={{ y: '108%', opacity: 0 }}
              animate={{ y: '0%', opacity: 1 }}
              transition={{
                duration: 0.56,
                delay: delay + idx * 0.045,
                ease: ATELIER_EASE,
              }}
            >
              {isAccent ? <em className="italic text-terra-ink">{word}</em> : word}
            </motion.span>
            {idx < words.length - 1 ? '\u00A0' : ''}
          </span>
        );
      })}
    </span>
  );
}

/**
 * Smooth viewport blur-fade entrance (adapted from magicui BlurFade).
 */
export function BlurFade({
  children,
  className = '',
  delay = 0,
  yOffset = 14,
}: {
  children: ReactNode;
  className?: string;
  delay?: number;
  yOffset?: number;
}) {
  const prefersReduced = useReducedMotion();

  if (prefersReduced) {
    return <div className={className}>{children}</div>;
  }

  return (
    <motion.div
      initial={{ opacity: 0, y: yOffset, filter: 'blur(4px)' }}
      whileInView={{ opacity: 1, y: 0, filter: 'blur(0px)' }}
      viewport={{ once: true, amount: 0.16 }}
      transition={{ duration: 0.52, delay, ease: ATELIER_EASE }}
      className={className}
    >
      {children}
    </motion.div>
  );
}

/**
 * Subtle spring magnetic cursor pull for primary CTAs (adapted from motion-primitives Magnetic).
 */
export function Magnetic({
  children,
  className = '',
  strength = 0.16,
}: {
  children: ReactNode;
  className?: string;
  strength?: number;
}) {
  const prefersReduced = useReducedMotion();
  const canHoverFine = useCanHoverFine();
  const ref = useRef<HTMLDivElement>(null);
  const x = useMotionValue(0);
  const y = useMotionValue(0);
  const springX = useSpring(x, { stiffness: 260, damping: 20, mass: 0.2 });
  const springY = useSpring(y, { stiffness: 260, damping: 20, mass: 0.2 });

  const enabled = canHoverFine && !prefersReduced;

  const handleMouseMove = (event: ReactMouseEvent<HTMLDivElement>) => {
    if (!enabled || !ref.current) return;
    const rect = ref.current.getBoundingClientRect();
    const dx = event.clientX - (rect.left + rect.width / 2);
    const dy = event.clientY - (rect.top + rect.height / 2);
    x.set(dx * strength);
    y.set(dy * strength);
  };

  const handleMouseLeave = () => {
    x.set(0);
    y.set(0);
  };

  return (
    <motion.div
      ref={ref}
      onMouseMove={handleMouseMove}
      onMouseLeave={handleMouseLeave}
      style={enabled ? { x: springX, y: springY } : undefined}
      className={`inline-flex ${className}`}
    >
      {children}
    </motion.div>
  );
}

/**
 * Primary CTA with subtle silk light sweep (adapted from magicui ShimmerButton).
 */
type ShimmerCtaProps =
  | ({
      to: LinkProps['to'];
      children: ReactNode;
      className?: string;
      variant?: 'espresso' | 'ivory';
    } & Omit<LinkProps, 'to' | 'className' | 'children'>)
  | ({
      to?: undefined;
      children: ReactNode;
      className?: string;
      variant?: 'espresso' | 'ivory';
      onClick?: (event: ReactMouseEvent<HTMLButtonElement>) => void;
      type?: 'button' | 'submit' | 'reset';
      disabled?: boolean;
      title?: string;
      'aria-label'?: string;
    });

export function ShimmerCta(props: ShimmerCtaProps) {
  const { children, className = '', variant = 'espresso' } = props;
  const surfaceClass =
    variant === 'ivory'
      ? 'bg-alabaster text-ink border-champagne hover:bg-surface'
      : 'bg-espresso text-alabaster border-espresso hover:bg-[#2c2825]';
  const shimmerTint =
    variant === 'ivory'
      ? 'via-terra/20'
      : 'via-champagne/20';

  const baseClass = `relative inline-flex min-h-[44px] items-center justify-center gap-2 overflow-hidden rounded-full border px-6 text-sm font-medium leading-none no-underline transition-[transform,background-color,border-color,opacity] duration-150 ease-[cubic-bezier(0.23,1,0.32,1)] active:scale-[0.97] cursor-pointer ${surfaceClass} ${className}`;

  const inner = (
    <>
      <span
        aria-hidden="true"
        className={`pointer-events-none absolute inset-y-0 left-0 w-1/2 bg-gradient-to-r from-transparent ${shimmerTint} to-transparent animate-atelier-shimmer`}
      />
      <span className="relative z-10 inline-flex items-center gap-2">{children}</span>
    </>
  );

  if (typeof props.to !== 'undefined') {
    const { to, children: _c, className: _cl, variant: _v, ...rest } = props;
    return (
      <Link to={to} className={baseClass} {...rest}>
        {inner}
      </Link>
    );
  }

  const {
    to: _t,
    children: _c,
    className: _cl,
    variant: _v,
    type = 'button',
    disabled,
    onClick,
    title,
    'aria-label': ariaLabel,
  } = props;
  return (
    <button
      type={type}
      disabled={disabled}
      onClick={onClick}
      title={title}
      aria-label={ariaLabel}
      className={`${baseClass} disabled:cursor-not-allowed disabled:opacity-60`}
    >
      {inner}
    </button>
  );
}

/**
 * Subtle 3D perspective tilt + radial studio spotlight (adapted from motion-primitives Tilt & Spotlight).
 */
export function TiltSpotlightCard({
  children,
  className = '',
  tone = 'light',
}: {
  children: ReactNode;
  className?: string;
  tone?: 'light' | 'dark';
}) {
  const prefersReduced = useReducedMotion();
  const canHoverFine = useCanHoverFine();
  const ref = useRef<HTMLDivElement>(null);
  const rotateX = useSpring(0, { stiffness: 220, damping: 24 });
  const rotateY = useSpring(0, { stiffness: 220, damping: 24 });
  const mouseX = useMotionValue(-999);
  const mouseY = useMotionValue(-999);
  const [hovered, setHovered] = useState(false);

  const enabled = canHoverFine && !prefersReduced;
  const spotColor =
    tone === 'dark' ? 'rgba(232, 223, 209, 0.12)' : 'rgba(198, 125, 75, 0.11)';
  const spotlightBg = useMotionTemplate`radial-gradient(240px circle at ${mouseX}px ${mouseY}px, ${spotColor}, transparent 75%)`;

  const handleMouseMove = (event: ReactMouseEvent<HTMLDivElement>) => {
    if (!enabled || !ref.current) return;
    const rect = ref.current.getBoundingClientRect();
    const px = event.clientX - rect.left;
    const py = event.clientY - rect.top;
    mouseX.set(px);
    mouseY.set(py);
    const nx = (px / rect.width - 0.5) * 2;
    const ny = (py / rect.height - 0.5) * 2;
    rotateX.set(-ny * 3.5);
    rotateY.set(nx * 3.5);
  };

  const handleMouseLeave = () => {
    setHovered(false);
    rotateX.set(0);
    rotateY.set(0);
  };

  return (
    <motion.div
      ref={ref}
      onMouseEnter={() => enabled && setHovered(true)}
      onMouseMove={handleMouseMove}
      onMouseLeave={handleMouseLeave}
      style={
        enabled
          ? {
              transformPerspective: 900,
              rotateX,
              rotateY,
            }
          : undefined
      }
      className={`relative overflow-hidden ${className}`}
    >
      {enabled && (
        <motion.div
          aria-hidden="true"
          className="pointer-events-none absolute inset-0 z-10 transition-opacity duration-200"
          style={{
            background: spotlightBg,
            opacity: hovered ? 1 : 0,
          }}
        />
      )}
      {children}
    </motion.div>
  );
}

/**
 * Fashion house marquee divider strip (adapted from magicui Marquee).
 */
export function EditorialMarquee({
  items,
  className = '',
}: {
  items: readonly string[];
  className?: string;
}) {
  return (
    <div
      aria-hidden="true"
      className={`group relative overflow-hidden border-y border-sand bg-surface py-3.5 [mask-image:linear-gradient(to_right,transparent,black_8%,black_92%,transparent)] ${className}`}
    >
      <div className="flex w-max animate-atelier-marquee whitespace-nowrap">
        {[0, 1].map((dup) => (
          <div key={dup} className="flex shrink-0 items-center">
            {items.map((item, idx) => (
              <span
                key={`${dup}-${idx}`}
                className="inline-flex items-center gap-6 px-6 text-[11px] font-medium uppercase tracking-[0.22em] text-umber"
              >
                <span>{item}</span>
                <span className="h-1 w-1 rounded-full bg-brass" />
              </span>
            ))}
          </div>
        ))}
      </div>
    </div>
  );
}

/**
 * Traveling hairline light beam around featured dark frames (adapted from magicui BorderBeam).
 */
export function BorderBeam({ className = '' }: { className?: string }) {
  const prefersReduced = useReducedMotion();
  if (prefersReduced) return null;

  return (
    <div
      aria-hidden="true"
      className={`pointer-events-none absolute inset-0 rounded-[inherit] border border-transparent [mask-clip:padding-box,border-box] [mask-composite:intersect] [mask-image:linear-gradient(transparent,transparent),linear-gradient(#000,#000)] ${className}`}
    >
      <div className="absolute aspect-square w-36 animate-atelier-beam bg-[radial-gradient(circle,rgba(232,223,209,0.75)_0%,rgba(198,125,75,0.45)_42%,transparent_72%)]" />
    </div>
  );
}

const BURST_VECTORS = [
  { x: 0, y: -18 },
  { x: 13, y: -13 },
  { x: 18, y: 0 },
  { x: 13, y: 13 },
  { x: 0, y: 18 },
  { x: -13, y: 13 },
  { x: -18, y: 0 },
  { x: -13, y: -13 },
] as const;

/**
 * Tactile spring reaction button with subtle radial spark burst on activation.
 */
export function BurstReactionButton({
  active,
  onClick,
  ariaLabel,
  ariaPressed,
  title,
  disabled,
  className = '',
  burstColor = 'terra',
  children,
}: {
  active: boolean;
  onClick?: (event: ReactMouseEvent<HTMLButtonElement>) => void;
  ariaLabel?: string;
  ariaPressed?: boolean;
  title?: string;
  disabled?: boolean;
  className?: string;
  burstColor?: 'terra' | 'brass';
  children: ReactNode;
}) {
  const prefersReduced = useReducedMotion();
  const [burstKey, setBurstKey] = useState(0);

  const handleClick = (event: ReactMouseEvent<HTMLButtonElement>) => {
    if (!active && !prefersReduced) {
      setBurstKey((k) => k + 1);
    }
    onClick?.(event);
  };

  const dotColor = burstColor === 'brass' ? 'bg-brass' : 'bg-terra';

  return (
    <motion.button
      type="button"
      onClick={handleClick}
      disabled={disabled}
      aria-label={ariaLabel}
      aria-pressed={ariaPressed ?? active}
      title={title}
      whileTap={prefersReduced ? undefined : { scale: 0.88 }}
      animate={
        !prefersReduced && burstKey > 0
          ? { scale: [1, 1.18, 0.96, 1] }
          : { scale: 1 }
      }
      transition={{ duration: 0.34, ease: ATELIER_EASE }}
      className={`relative cursor-pointer ${className}`}
    >
      {children}

      <AnimatePresence>
        {!prefersReduced && burstKey > 0 && (
          <span
            key={burstKey}
            aria-hidden="true"
            className="pointer-events-none absolute inset-0 flex items-center justify-center overflow-visible"
          >
            {BURST_VECTORS.map((vec, idx) => (
              <motion.span
                key={idx}
                initial={{ x: 0, y: 0, scale: 0.4, opacity: 0.95 }}
                animate={{ x: vec.x, y: vec.y, scale: 1, opacity: 0 }}
                exit={{ opacity: 0 }}
                transition={{ duration: 0.42, ease: ATELIER_EASE }}
                className={`absolute h-1.5 w-1.5 rounded-full ${dotColor}`}
              />
            ))}
          </span>
        )}
      </AnimatePresence>
    </motion.button>
  );
}

/**
 * Editorial AI waiting sweep: either a mirror scan beam or a warm shimmering card placeholder.
 */
export function AtelierScanBeam({
  variant = 'card',
  label,
  className = '',
}: {
  variant?: 'mirror' | 'card';
  label?: string;
  className?: string;
}) {
  const prefersReduced = useReducedMotion();

  if (variant === 'mirror') {
    return (
      <div
        aria-hidden="true"
        className={`pointer-events-none absolute inset-0 z-20 overflow-hidden ${className}`}
      >
        {!prefersReduced && (
          <div className="absolute inset-x-0 top-0 h-24 animate-atelier-scan bg-gradient-to-b from-transparent via-brass/25 to-transparent">
            <div className="mx-auto mt-12 h-[2px] w-[88%] rounded-full bg-gradient-to-r from-transparent via-champagne/90 to-transparent shadow-[0_0_16px_rgba(232,223,209,0.75)]" />
          </div>
        )}
      </div>
    );
  }

  return (
    <div
      className={`relative overflow-hidden rounded-2xl border border-sand bg-surface p-5 ${className}`}
    >
      {!prefersReduced && (
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-0 -translate-x-full animate-atelier-card-shimmer bg-gradient-to-r from-transparent via-terra/10 to-transparent"
        />
      )}
      <div className="relative z-10 flex items-center gap-3">
        <span className="h-2.5 w-2.5 shrink-0 rounded-full bg-terra animate-pulse" aria-hidden="true" />
        <p className="m-0 text-sm font-medium text-ink">
          {label ?? 'Trợ lý thời trang đang chuẩn bị gợi ý cho bạn…'}
        </p>
      </div>
      <div className="relative z-10 mt-3.5 space-y-2">
        <div className="h-3 w-3/4 rounded-full bg-stone" />
        <div className="h-3 w-1/2 rounded-full bg-stone/75" />
      </div>
    </div>
  );
}

/**
 * Smooth modal backdrop + panel scale/fade wrapper.
 */
export function AtelierModalBackdrop({
  open,
  onClose,
  children,
  panelClassName = '',
  zIndexClass = 'z-50',
  ariaLabel,
  role = 'dialog',
}: {
  open: boolean;
  onClose?: () => void;
  children: ReactNode;
  panelClassName?: string;
  zIndexClass?: string;
  ariaLabel?: string;
  role?: 'dialog' | 'alertdialog';
}) {
  const prefersReduced = useReducedMotion();

  return (
    <AnimatePresence>
      {open && (
        <motion.div
          initial={{ opacity: 0 }}
          animate={{ opacity: 1 }}
          exit={{ opacity: 0 }}
          transition={{ duration: prefersReduced ? 0.08 : 0.18 }}
          onClick={(e) => {
            if (e.target === e.currentTarget) onClose?.();
          }}
          className={`fixed inset-0 ${zIndexClass} flex items-center justify-center bg-ink/45 p-4 backdrop-blur-[2px]`}
        >
          <motion.div
            role={role}
            aria-modal="true"
            aria-label={ariaLabel}
            initial={prefersReduced ? { opacity: 0 } : { opacity: 0, scale: 0.96, y: 10 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={prefersReduced ? { opacity: 0 } : { opacity: 0, scale: 0.97, y: 6 }}
            transition={{ duration: prefersReduced ? 0.1 : 0.2, ease: ATELIER_EASE }}
            onClick={(e) => e.stopPropagation()}
            className={panelClassName}
          >
            {children}
          </motion.div>
        </motion.div>
      )}
    </AnimatePresence>
  );
}

/**
 * Smooth height + opacity collapsible section wrapper.
 */
export function CollapsiblePanel({
  open,
  children,
  className = '',
}: {
  open: boolean;
  children: ReactNode;
  className?: string;
}) {
  const prefersReduced = useReducedMotion();

  return (
    <AnimatePresence initial={false}>
      {open && (
        <motion.div
          initial={prefersReduced ? false : { opacity: 0, height: 0 }}
          animate={{ opacity: 1, height: 'auto' }}
          exit={prefersReduced ? undefined : { opacity: 0, height: 0 }}
          transition={{ duration: prefersReduced ? 0.08 : 0.22, ease: ATELIER_EASE }}
          className={`overflow-hidden ${className}`}
        >
          {children}
        </motion.div>
      )}
    </AnimatePresence>
  );
}
