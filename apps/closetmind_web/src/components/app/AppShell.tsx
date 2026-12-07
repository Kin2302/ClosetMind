import { useEffect, useState, type ReactNode } from 'react';
import { Link, NavLink, useLocation, useNavigate } from 'react-router-dom';
import { motion, useReducedMotion } from 'motion/react';
import { CalendarDays, LogOut, Shirt, Sparkles, Users } from 'lucide-react';
import { getGreetingName, useAuth } from '../../auth/AuthContext';
import { checkBackendHealth, type BackendHealthStatus } from '../../lib/apiHealth';

export function AppShell({ children }: { children: ReactNode }) {
  const { user, signOut } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const prefersReduced = useReducedMotion();
  const [healthStatus, setHealthStatus] = useState<BackendHealthStatus>('waking');
  const isRoomRoute =
    location.pathname.startsWith('/app/rooms') ||
    location.pathname.startsWith('/dev/room-preview');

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
      {/* Desktop & Mobile Top Editorial Navbar */}
      <header className="sticky top-0 z-40 border-b border-sand bg-alabaster/90 backdrop-blur-md">
        <div className="mx-auto flex h-16 max-w-[1320px] items-center justify-between gap-4 px-5 sm:px-8 lg:px-10">
          <div className="flex items-center gap-8">
            <Link to="/" className="font-serif text-2xl font-medium text-ink no-underline">
              ClosetMind
            </Link>

            <nav aria-label="Điều hướng ứng dụng" className="hidden items-center gap-1 md:flex">
              <NavLink
                to="/app/closet"
                className={({ isActive }) =>
                  `relative flex h-16 items-center gap-2 whitespace-nowrap px-4 text-[15px] no-underline transition-colors ${
                    isActive ? 'font-semibold text-ink' : 'font-medium text-umber hover:text-ink'
                  }`
                }
              >
                {({ isActive }) => (
                  <>
                    <Shirt className="h-4 w-4" aria-hidden="true" />
                    <span
                      className={`text-xs font-semibold tracking-[0.08em] tabular-nums ${
                        isActive ? 'text-terra-ink' : 'text-umber'
                      }`}
                    >
                      01
                    </span>
                    <span>Tủ đồ</span>
                    {isActive && (
                      <span
                        aria-hidden="true"
                        className="absolute inset-x-4 bottom-0 h-[2.5px] rounded-full bg-espresso"
                      />
                    )}
                  </>
                )}
              </NavLink>

              <NavLink
                to="/app/planner"
                className={({ isActive }) =>
                  `relative flex h-16 items-center gap-2 whitespace-nowrap px-4 text-[15px] no-underline transition-colors ${
                    isActive ? 'font-semibold text-ink' : 'font-medium text-umber hover:text-ink'
                  }`
                }
              >
                {({ isActive }) => (
                  <>
                    <CalendarDays className="h-4 w-4" aria-hidden="true" />
                    <span
                      className={`text-xs font-semibold tracking-[0.08em] tabular-nums ${
                        isActive ? 'text-terra-ink' : 'text-umber'
                      }`}
                    >
                      02
                    </span>
                    <span>Lịch tuần</span>
                    {isActive && (
                      <span
                        aria-hidden="true"
                        className="absolute inset-x-4 bottom-0 h-[2.5px] rounded-full bg-espresso"
                      />
                    )}
                  </>
                )}
              </NavLink>

              <NavLink
                to="/app/try-on"
                className={({ isActive }) =>
                  `relative flex h-16 items-center gap-2 whitespace-nowrap px-4 text-[15px] no-underline transition-colors ${
                    isActive ? 'font-semibold text-ink' : 'font-medium text-umber hover:text-ink'
                  }`
                }
              >
                {({ isActive }) => (
                  <>
                    <Sparkles className="h-4 w-4" aria-hidden="true" />
                    <span
                      className={`text-xs font-semibold tracking-[0.08em] tabular-nums ${
                        isActive ? 'text-terra-ink' : 'text-umber'
                      }`}
                    >
                      03
                    </span>
                    <span>Thử đồ AI</span>
                    {isActive && (
                      <span
                        aria-hidden="true"
                        className="absolute inset-x-4 bottom-0 h-[2.5px] rounded-full bg-espresso"
                      />
                    )}
                  </>
                )}
              </NavLink>

              <NavLink
                to="/app/rooms"
                className={({ isActive }) =>
                  `relative flex h-16 items-center gap-2 whitespace-nowrap px-4 text-[15px] no-underline transition-colors ${
                    isActive ? 'font-semibold text-ink' : 'font-medium text-umber hover:text-ink'
                  }`
                }
              >
                {({ isActive }) => (
                  <>
                    <Users className="h-4 w-4" aria-hidden="true" />
                    <span
                      className={`text-xs font-semibold tracking-[0.08em] tabular-nums ${
                        isActive ? 'text-terra-ink' : 'text-umber'
                      }`}
                    >
                      04
                    </span>
                    <span>Phòng chung</span>
                    {isActive && (
                      <span
                        aria-hidden="true"
                        className="absolute inset-x-4 bottom-0 h-[2.5px] rounded-full bg-espresso"
                      />
                    )}
                  </>
                )}
              </NavLink>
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
              className="flex min-h-[44px] min-w-[44px] items-center justify-center rounded-full border border-sand bg-surface text-umber transition-colors hover:bg-stone hover:text-ink md:hidden cursor-pointer"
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

      {/* Main Content */}
      <motion.main
        initial={prefersReduced ? false : { opacity: 0, y: 10 }}
        animate={prefersReduced ? undefined : { opacity: 1, y: 0 }}
        transition={prefersReduced ? { duration: 0 } : { duration: 0.26, ease: [0.22, 1, 0.36, 1] }}
        className={`min-w-0 ${isRoomRoute ? 'pb-[76px] md:pb-0' : 'pb-28 md:pb-12'}`}
      >
        {children}
      </motion.main>

      {/* Mobile Bottom Dock */}
      <nav
        aria-label="Thanh điều hướng di động"
        className="fixed inset-x-3 bottom-4 z-30 flex items-center justify-between gap-1 rounded-full border border-sand bg-surface/95 p-1.5 shadow-md backdrop-blur-md md:hidden"
      >
        <NavLink
          to="/app/closet"
          className={({ isActive }) =>
            `flex min-h-[48px] flex-1 flex-col items-center justify-center gap-0.5 rounded-full px-1.5 py-1 text-xs font-medium leading-tight no-underline transition-colors ${
              isActive ? 'bg-espresso text-alabaster' : 'text-umber'
            }`
          }
        >
          <Shirt className="h-4 w-4 shrink-0" aria-hidden="true" />
          <span>Tủ đồ</span>
        </NavLink>

        <NavLink
          to="/app/planner"
          className={({ isActive }) =>
            `flex min-h-[48px] flex-1 flex-col items-center justify-center gap-0.5 rounded-full px-1.5 py-1 text-xs font-medium leading-tight no-underline transition-colors ${
              isActive ? 'bg-espresso text-alabaster' : 'text-umber'
            }`
          }
        >
          <CalendarDays className="h-4 w-4 shrink-0" aria-hidden="true" />
          <span>Lịch tuần</span>
        </NavLink>

        <NavLink
          to="/app/try-on"
          className={({ isActive }) =>
            `flex min-h-[48px] flex-1 flex-col items-center justify-center gap-0.5 rounded-full px-1.5 py-1 text-xs font-medium leading-tight no-underline transition-colors ${
              isActive ? 'bg-espresso text-alabaster' : 'text-umber'
            }`
          }
        >
          <Sparkles className="h-4 w-4 shrink-0" aria-hidden="true" />
          <span>Thử đồ</span>
        </NavLink>

        <NavLink
          to="/app/rooms"
          className={({ isActive }) =>
            `flex min-h-[48px] flex-1 flex-col items-center justify-center gap-0.5 rounded-full px-1.5 py-1 text-xs font-medium leading-tight no-underline transition-colors ${
              isActive ? 'bg-espresso text-alabaster' : 'text-umber'
            }`
          }
        >
          <Users className="h-4 w-4 shrink-0" aria-hidden="true" />
          <span>Phòng chung</span>
        </NavLink>
      </nav>
    </div>
  );
}
