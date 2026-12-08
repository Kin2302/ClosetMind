import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { Menu, X } from 'lucide-react';
import { useAuth } from '../auth/AuthContext';
import { checkBackendHealth } from '../lib/apiHealth';
import { SmoothScrollProvider } from '../components/motion/SmoothScrollProvider';
import { EditorialMarquee, ScrollProgressRail } from '../components/motion/AtelierMotion';
import { LandingHero } from '../components/landing/LandingHero';
import { TryOnShowcaseSection } from '../components/landing/TryOnShowcaseSection';
import { WeeklyLookbookSection } from '../components/landing/WeeklyLookbookSection';
import { SharedRoomAndFinalCta } from '../components/landing/SharedRoomAndFinalCta';

const NAV_LINKS = [
  { label: 'Thử đồ AI', href: '#thu-do' },
  { label: 'Lịch tuần', href: '#lich-tuan' },
  { label: 'Phòng chung', href: '#phong-chung' },
  { label: 'Bắt đầu ngay', href: '#tai-android' },
] as const;

const MARQUEE_ITEMS = [
  'GỢI Ý PHỐI ĐỒ THEO THỜI TIẾT',
  'GƯƠNG THỬ ĐỒ GIỮ NGUYÊN DÁNG THẬT',
  'PHÒNG CHUNG HỎI Ý KIẾN BẠN BÈ',
  'XẾP VALI GỌN NHẸ CHO MỌI CHUYẾN ĐI',
  'MẶC ĐẸP MỖI SÁNG KHÔNG CẦN ĐẮN ĐO',
] as const;

export function LandingPage() {
  const { user } = useAuth();
  const prefersReduced = useReducedMotion();
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    void checkBackendHealth(controller.signal).catch(() => {});
    return () => controller.abort();
  }, []);

  useEffect(() => {
    if (!mobileMenuOpen) return;
    const handleKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setMobileMenuOpen(false);
    };
    window.addEventListener('keydown', handleKey);
    return () => window.removeEventListener('keydown', handleKey);
  }, [mobileMenuOpen]);

  const primaryAppPath = user ? '/app/closet' : '/login';

  return (
    <SmoothScrollProvider>
      <div className="min-h-screen bg-alabaster text-ink">
        <a href="#main-content" className="skip-link">
          Bỏ qua đến nội dung chính
        </a>

        {/* Sticky Editorial Header */}
        <header className="sticky top-0 z-50 border-b border-sand bg-alabaster/90 backdrop-blur-md">
          <div className="mx-auto flex h-16 max-w-[1320px] items-center justify-between px-5 sm:px-6 lg:px-10">
            <Link to="/" className="font-serif text-2xl font-medium text-ink no-underline">
              ClosetMind
            </Link>

            <nav aria-label="Điều hướng trang chủ" className="hidden items-center gap-8 text-sm md:flex">
              {NAV_LINKS.map((item) => (
                <a
                  key={item.href}
                  href={item.href}
                  className="relative py-1 text-umber no-underline transition-colors duration-150 hover:text-ink after:absolute after:inset-x-0 after:bottom-0 after:h-px after:origin-left after:scale-x-0 after:bg-ink after:transition-transform after:duration-200 after:ease-[cubic-bezier(0.23,1,0.32,1)] hover:after:scale-x-100"
                >
                  {item.label}
                </a>
              ))}
            </nav>

            <div className="flex items-center gap-2.5">
              <Link to={primaryAppPath} className="btn-primary hidden sm:inline-flex">
                {user ? 'Vào tủ đồ' : 'Mở tủ đồ'}
              </Link>

              <button
                type="button"
                aria-label={mobileMenuOpen ? 'Đóng menu' : 'Mở menu'}
                aria-expanded={mobileMenuOpen}
                onClick={() => setMobileMenuOpen((v) => !v)}
                className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-surface text-ink md:hidden cursor-pointer"
              >
                {mobileMenuOpen ? <X className="h-5 w-5" /> : <Menu className="h-5 w-5" />}
              </button>
            </div>
          </div>

          <ScrollProgressRail />

          <AnimatePresence>
            {mobileMenuOpen && (
              <motion.div
                initial={prefersReduced ? false : { opacity: 0, height: 0 }}
                animate={{ opacity: 1, height: 'auto' }}
                exit={prefersReduced ? undefined : { opacity: 0, height: 0 }}
                transition={{ duration: 0.2, ease: [0.23, 1, 0.32, 1] }}
                className="overflow-hidden border-t border-sand bg-surface md:hidden"
              >
                <div className="px-5 py-4">
                  <div className="flex flex-col gap-1">
                    {NAV_LINKS.map((item) => (
                      <a
                        key={item.href}
                        href={item.href}
                        onClick={() => setMobileMenuOpen(false)}
                        className="flex min-h-[44px] items-center text-sm font-medium text-ink no-underline"
                      >
                        {item.label}
                      </a>
                    ))}
                    <Link
                      to={primaryAppPath}
                      onClick={() => setMobileMenuOpen(false)}
                      className="btn-primary mt-3 w-full"
                    >
                      {user ? 'Vào tủ đồ' : 'Mở tủ đồ trên Web'}
                    </Link>
                  </div>
                </div>
              </motion.div>
            )}
          </AnimatePresence>
        </header>

        <main id="main-content">
          <LandingHero primaryAppPath={primaryAppPath} />
          <EditorialMarquee items={MARQUEE_ITEMS} />
          <TryOnShowcaseSection />
          <WeeklyLookbookSection />
          <SharedRoomAndFinalCta primaryAppPath={primaryAppPath} />
        </main>

        {/* Minimal Editorial Footer */}
        <footer className="border-t border-sand bg-surface py-10">
          <div className="mx-auto flex max-w-[1320px] flex-col items-start justify-between gap-4 px-5 text-sm text-umber sm:flex-row sm:items-center sm:px-6 lg:px-10">
            <div>
              <span className="font-serif text-lg font-medium text-ink">ClosetMind</span>
              <span className="ml-3 text-xs text-umber">
                Trợ lý phối đồ cá nhân mỗi ngày
              </span>
            </div>

            <div className="flex flex-wrap items-center gap-6 text-xs">
              <a href="#thu-do" className="text-umber no-underline hover:text-ink">
                Thử đồ AI
              </a>
              <a href="#lich-tuan" className="text-umber no-underline hover:text-ink">
                Lịch tuần
              </a>
              <a href="#phong-chung" className="text-umber no-underline hover:text-ink">
                Phòng chung
              </a>
              <Link to={primaryAppPath} className="font-medium text-ink no-underline hover:text-terra-ink">
                Đăng nhập Web
              </Link>
            </div>
          </div>
        </footer>
      </div>
    </SmoothScrollProvider>
  );
}
