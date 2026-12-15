import { useEffect, useRef, useState, type ReactNode } from 'react';
import { Link, NavLink, useLocation, useNavigate, useOutlet } from 'react-router-dom';
import { AnimatePresence, motion, useIsPresent, useReducedMotion } from 'motion/react';
import { CalendarDays, LogOut, Shirt, Sparkles, Users } from 'lucide-react';
import { getGreetingName, useAuth } from '../../auth/AuthContext';
import { checkBackendHealth, type BackendHealthStatus } from '../../lib/apiHealth';

const NAV_ITEMS = [
  { to: '/app/closet', devPrefix: '/dev/closet-preview', num: '01', label: 'Tủ đồ', mobileLabel: 'Tủ đồ', icon: Shirt },
  { to: '/app/planner', devPrefix: '/dev/planner-preview', num: '02', label: 'Phối đồ', mobileLabel: 'Phối đồ', icon: CalendarDays },
  { to: '/app/try-on', devPrefix: '/dev/tryon-preview', num: '03', label: 'Thử đồ AI', mobileLabel: 'Thử đồ', icon: Sparkles },
  { to: '/app/rooms', devPrefix: '/dev/room-preview', num: '04', label: 'Phòng chung', mobileLabel: 'Phòng chung', icon: Users },
] as const;

function resolveSectionIndex(pathname: string): number {
  const idx = NAV_ITEMS.findIndex(
    (item) => pathname.startsWith(item.to) || pathname.startsWith(item.devPrefix),
  );
  return idx >= 0 ? idx : 0;
}

function FrozenOutlet() {
  const isPresent = useIsPresent();
  const outlet = useOutlet();
  const lastOutletRef = useRef(outlet);
  if (isPresent) {
    lastOutletRef.current = outlet;
  }
  return lastOutletRef.current;
}

export function AppShell({ children }: { children?: ReactNode }) {
  const { user, signOut } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const prefersReduced = useReducedMotion();
  const [healthStatus, setHealthStatus] = useState<BackendHealthStatus>('waking');
  const isRoomRoute =
    location.pathname.startsWith('/app/rooms') ||
    location.pathname.startsWith('/dev/room-preview');

  const sectionIndex = resolveSectionIndex(location.pathname);
  const sectionKey = NAV_ITEMS[sectionIndex]?.to ?? location.pathname;

  // Synchronous previous-index tracking so tab slide direction is accurate on frame 1
  const [navState, setNavState] = useState<{ index: number; direction: 1 | -1 }>({
    index: sectionIndex,
    direction: 1,
  });
  if (navState.index !== sectionIndex) {
    setNavState({
      index: sectionIndex,
      direction: sectionIndex > navState.index ? 1 : -1,
    });
  }
  const navDirection = navState.direction;

  useEffect(() => {
    const controller = new AbortController();
    void checkBackendHealth(controller.signal).then((res) => {
      if (!controller.signal.aborted) setHealthStatus(res.status);
    });
    return () => controller.abort();
  }, []);

  const handleSignOut = async () => {
    await signOut();
    navigate('/', { replace: true });
  };

  const statusText =
    healthStatus === 'ready'
      ? 'Trợ lý AI sẵn sàng'
      : healthStatus === 'waking'
        ? 'Đang đánh thức AI…'
        : 'AI tạm ngoại tuyến';

  const statusDot =
    healthStatus === 'ready'
      ? 'bg-sage'
      : healthStatus === 'waking'
        ? 'bg-terra'
        : 'bg-umber/45';

  return (
    <div className="min-h-screen bg-alabaster text-ink">
      <a href="#app-main-content" className="skip-link">
        Bỏ qua đến nội dung chính
      </a>

      {/* Desktop & Mobile Top Editorial Navbar */}
      <header className="sticky top-0 z-40 border-b border-sand bg-alabaster/90 backdrop-blur-md">
        <div className="mx-auto flex h-16 max-w-[1320px] items-center justify-between gap-4 px-5 sm:px-8 lg:px-10">
          <div className="flex items-center gap-8">
            <Link to="/" className="font-serif text-2xl font-medium text-ink no-underline">
              ClosetMind
            </Link>

            <nav aria-label="Điều hướng ứng dụng" className="hidden items-center gap-1 md:flex">
              {NAV_ITEMS.map((item) => {
                const Icon = item.icon;
                const isPreviewActive = location.pathname.startsWith(item.devPrefix);
                return (
                  <NavLink
                    key={item.to}
                    to={item.to}
                    className={({ isActive }) => {
                      const active = isActive || isPreviewActive;
                      return `relative flex h-16 items-center gap-2 whitespace-nowrap px-4 text-[15px] no-underline transition-colors duration-150 active:scale-[0.97] ${
                        active ? 'font-semibold text-ink' : 'font-medium text-umber hover:text-ink'
                      }`;
                    }}
                  >
                    {({ isActive }) => {
                      const active = isActive || isPreviewActive;
                      return (
                        <>
                          <Icon className="h-4 w-4" aria-hidden="true" />
                          <span
                            className={`text-xs font-semibold tracking-[0.08em] tabular-nums ${
                              active ? 'text-terra-ink' : 'text-umber'
                            }`}
                          >
                            {item.num}
                          </span>
                          <span>{item.label}</span>
                          {active && (
                            <motion.span
                              layoutId="app-nav-underline"
                              transition={
                                prefersReduced
                                  ? { duration: 0 }
                                  : { type: 'spring', stiffness: 460, damping: 36 }
                              }
                              aria-hidden="true"
                              className="absolute inset-x-4 bottom-0 h-[2.5px] rounded-full bg-espresso"
                            />
                          )}
                        </>
                      );
                    }}
                  </NavLink>
                );
              })}
            </nav>
          </div>

          <div className="flex items-center gap-3 sm:gap-4">
            <div
              className="hidden items-center gap-2 rounded-full border border-sand bg-surface px-3 py-1.5 text-xs text-umber lg:inline-flex"
              title={statusText}
            >
              <span className={`h-2 w-2 rounded-full ${statusDot}`} aria-hidden="true" />
              <span>{statusText}</span>
            </div>

            {user && (
              <div className="flex items-center gap-2.5">
                {user.photoUrl ? (
                  <img
                    src={user.photoUrl}
                    alt={user.displayName ?? 'Ảnh đại diện'}
                    className="h-9 w-9 rounded-full border border-sand object-cover"
                  />
                ) : (
                  <span className="flex h-9 w-9 items-center justify-center rounded-full border border-sand bg-terra-wash text-xs font-semibold text-terra-ink">
                    {(user.displayName?.[0] ?? user.email[0] ?? 'C').toUpperCase()}
                  </span>
                )}
                <span className="hidden text-sm font-medium text-ink sm:inline">
                  {getGreetingName(user)}
                </span>
              </div>
            )}

            <button
              type="button"
              onClick={handleSignOut}
              aria-label="Đăng xuất"
              className="flex min-h-[44px] min-w-[44px] items-center justify-center rounded-full border border-sand bg-surface text-umber transition-colors hover:bg-stone hover:text-ink active:scale-[0.97] md:hidden cursor-pointer"
            >
              <LogOut className="h-4 w-4" aria-hidden="true" />
            </button>

            <button
              type="button"
              onClick={handleSignOut}
              className="btn-secondary hidden !min-h-[40px] !px-4 text-xs md:inline-flex"
            >
              <LogOut className="h-3.5 w-3.5" aria-hidden="true" />
              Đăng xuất
            </button>
          </div>
        </div>
      </header>

      {/* Main Content with Smooth Directional Route Transition */}
      <AnimatePresence mode="wait" initial={false}>
        <motion.main
          id="app-main-content"
          key={sectionKey}
          initial={prefersReduced ? { opacity: 0 } : { opacity: 0, x: navDirection * 14 }}
          animate={{ opacity: 1, x: 0 }}
          exit={prefersReduced ? { opacity: 0 } : { opacity: 0, x: -navDirection * 10 }}
          transition={{
            duration: prefersReduced ? 0.1 : 0.22,
            ease: [0.23, 1, 0.32, 1],
          }}
          className={`min-w-0 ${isRoomRoute ? 'pb-[76px] md:pb-0' : 'pb-28 md:pb-12'}`}
        >
          {children ?? <FrozenOutlet />}
        </motion.main>
      </AnimatePresence>

      {/* Mobile Bottom Dock with Gliding Pill */}
      <nav
        aria-label="Thanh điều hướng di động"
        className="fixed inset-x-3 bottom-4 z-30 flex items-center justify-between gap-1 rounded-full border border-sand bg-surface/95 p-1.5 pb-[calc(0.375rem+env(safe-area-inset-bottom))] shadow-md backdrop-blur-md md:hidden"
      >
        {NAV_ITEMS.map((item) => {
          const Icon = item.icon;
          const isPreviewActive = location.pathname.startsWith(item.devPrefix);
          return (
            <NavLink
              key={item.to}
              to={item.to}
              className={({ isActive }) => {
                const active = isActive || isPreviewActive;
                return `relative flex min-h-[48px] flex-1 flex-col items-center justify-center gap-0.5 rounded-full px-1.5 py-1 text-xs font-medium leading-tight no-underline transition-colors active:scale-[0.97] ${
                  active ? 'text-alabaster' : 'text-umber'
                }`;
              }}
            >
              {({ isActive }) => {
                const active = isActive || isPreviewActive;
                return (
                  <>
                    {active && (
                      <motion.span
                        layoutId="app-mobile-dock-pill"
                        transition={
                          prefersReduced
                            ? { duration: 0 }
                            : { type: 'spring', stiffness: 460, damping: 36 }
                        }
                        aria-hidden="true"
                        className="absolute inset-0 rounded-full bg-espresso"
                      />
                    )}
                    <Icon className="relative z-10 h-4 w-4 shrink-0" aria-hidden="true" />
                    <span className="relative z-10">{item.mobileLabel}</span>
                  </>
                );
              }}
            </NavLink>
          );
        })}
      </nav>
    </div>
  );
}
