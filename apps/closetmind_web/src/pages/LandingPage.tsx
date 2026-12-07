import { useState } from 'react';
import { Link } from 'react-router-dom';
import { motion, useReducedMotion } from 'motion/react';
import { ArrowRight, Lock, Menu, Smartphone, Sun, X } from 'lucide-react';
import { useAuth } from '../auth/AuthContext';
import { BeforeAfterCompare } from '../components/landing/BeforeAfterCompare';

const NAV_LINKS = [
  { label: 'Thử đồ AI', href: '#thu-do' },
  { label: 'Lịch tuần', href: '#lich-tuan' },
  { label: 'Phòng chung', href: '#phong-chung' },
  { label: 'Tải Android', href: '#tai-android' },
] as const;

const PILLARS = [
  { value: '7 ngày', label: 'phối đồ theo thời tiết' },
  { value: '2 lớp', label: 'phòng chung thời gian thực' },
  { value: '1 tài khoản', label: 'đồng bộ Web và Android' },
] as const;

const HERO_GARMENTS = [
  {
    name: 'Áo sơ mi lụa trắng kem',
    image: '/assets/studio/hero_ivory_shirt.png',
  },
  {
    name: 'Quần tây xếp ly ống suông',
    image: '/assets/sample_garments/pants_black_trousers.jpg',
  },
] as const;

interface DayOutfitItem {
  name: string;
  image: string;
}

interface DayPlanPreview {
  short: string;
  full: string;
  date: string;
  temp: string;
  weather: 'sun' | 'rain';
  occasion: string;
  title: string;
  reason: string;
  badges: string[];
  items: DayOutfitItem[];
}

const WEEK_DAYS: DayPlanPreview[] = [
  {
    short: 'T2',
    full: 'Thứ 2',
    date: '24',
    temp: '29°',
    weather: 'sun',
    occasion: 'Đi làm',
    title: 'Sơ mi lụa kem & quần tây suông',
    reason: 'Tông kem và than chì giữ tổng thể thanh lịch cho sáng đầu tuần, chất vải nhẹ thoáng cho ngày nắng.',
    badges: ['Tông trung tính', 'Cân bằng phom', 'Công sở gọn gàng'],
    items: [
      { name: 'Áo sơ mi lụa kem', image: '/assets/studio/hero_ivory_shirt.png' },
      { name: 'Quần tây suông đen', image: '/assets/sample_garments/pants_black_trousers.jpg' },
      { name: 'Giày sneaker trắng', image: '/assets/sample_garments/shoes_white_sneakers.jpg' },
    ],
  },
  {
    short: 'T3',
    full: 'Thứ 3',
    date: '25',
    temp: '30°',
    weather: 'sun',
    occasion: 'Họp nhóm',
    title: 'Áo polo navy & quần kaki be',
    reason: 'Màu xanh navy kết hợp be sáng tạo cảm giác chỉn chu nhưng vẫn thoải mái suốt cả ngày nắng.',
    badges: ['Smart Casual', 'Tương phản dịu', 'Thoáng mát'],
    items: [
      { name: 'Áo polo xanh navy', image: '/assets/sample_garments/top_navy_polo.jpg' },
      { name: 'Quần kaki màu be', image: '/assets/sample_garments/pants_beige_chinos.jpg' },
      { name: 'Giày sneaker trắng', image: '/assets/sample_garments/shoes_white_sneakers.jpg' },
    ],
  },
  {
    short: 'T4',
    full: 'Thứ 4',
    date: '26',
    temp: '27°',
    weather: 'rain',
    occasion: 'Đi làm',
    title: 'Váy midi xanh rêu & trench coat be',
    reason: 'Áo khoác dáng dài chắn gió mưa nhẹ, váy midi gọn gàng hạn chế bám nước khi di chuyển.',
    badges: ['Hợp trời mưa', 'Tông đất tự nhiên', 'Lớp khoác nhẹ'],
    items: [
      { name: 'Váy liền midi xanh rêu', image: '/assets/sample_garments/dress_olive_midi.jpg' },
      { name: 'Áo khoác trench coat be', image: '/assets/sample_garments/outer_beige_trench.jpg' },
    ],
  },
  {
    short: 'T5',
    full: 'Thứ 5',
    date: '27',
    temp: '26°',
    weather: 'rain',
    occasion: 'Thuyết trình',
    title: 'Cổ lọ đen, chân váy nâu & blazer xám',
    reason: 'Phối nhiều lớp giữ ấm nhẹ trong phòng điều hòa và trời mưa, phom blazer tăng vẻ chuyên nghiệp.',
    badges: ['Hợp trời mưa', 'Chỉn chu công sở', 'Cân bằng phom'],
    items: [
      { name: 'Áo blazer xám than', image: '/assets/sample_garments/outer_charcoal_blazer.jpg' },
      { name: 'Áo cổ lọ đen', image: '/assets/sample_garments/top_black_turtleneck.jpg' },
      { name: 'Chân váy midi nâu', image: '/assets/sample_garments/skirt_brown_midi.jpg' },
    ],
  },
  {
    short: 'T6',
    full: 'Thứ 6',
    date: '28',
    temp: '29°',
    weather: 'sun',
    occasion: 'Làm việc & dạo tối',
    title: 'Sơ mi be phom rộng & chân váy chữ A',
    reason: 'Áo sơ mi thả phom rộng cân bằng với chân váy chữ A gọn gàng, dễ chuyển từ văn phòng sang dạo tối.',
    badges: ['Cân bằng phom', 'Tông trung tính', 'Năng động'],
    items: [
      { name: 'Áo sơ mi be phom rộng', image: '/assets/sample_garments/top_cream_shirt.jpg' },
      { name: 'Chân váy chữ A đen', image: '/assets/sample_garments/skirt_black_mini.jpg' },
      { name: 'Giày sneaker trắng', image: '/assets/sample_garments/shoes_white_sneakers.jpg' },
    ],
  },
  {
    short: 'T7',
    full: 'Thứ 7',
    date: '29',
    temp: '31°',
    weather: 'sun',
    occasion: 'Cuối tuần',
    title: 'Áo thun trắng & quần kaki ống đứng',
    reason: 'Combo tối giản mát nhẹ cho ngày cuối tuần nắng cao, chất liệu cotton thoáng và dễ vận động.',
    badges: ['Tối giản', 'Hợp ngày nắng', 'Thoải mái'],
    items: [
      { name: 'Áo thun trắng cổ tròn', image: '/assets/sample_garments/top_white_tee.jpg' },
      { name: 'Quần kaki màu be', image: '/assets/sample_garments/pants_beige_chinos.jpg' },
      { name: 'Giày sneaker trắng', image: '/assets/sample_garments/shoes_white_sneakers.jpg' },
    ],
  },
  {
    short: 'CN',
    full: 'Chủ nhật',
    date: '30',
    temp: '28°',
    weather: 'rain',
    occasion: 'Cà phê chiều',
    title: 'Áo len sọc ngang & quần tây đen',
    reason: 'Điểm nhấn kẻ sọc nhẹ kết hợp quần trơn tối màu giúp bộ đồ nổi bật vừa đủ trong buổi chiều mưa.',
    badges: ['Hợp trời mưa', 'Một điểm nhấn họa tiết', 'Nhẹ nhàng'],
    items: [
      { name: 'Áo len mỏng kẻ sọc', image: '/assets/sample_garments/top_striped_knit.jpg' },
      { name: 'Quần tây suông đen', image: '/assets/sample_garments/pants_black_trousers.jpg' },
    ],
  },
];

const ROOM_FRIENDS = [
  { initials: 'Ng', cls: 'bg-terra-wash text-terra-ink' },
  { initials: 'Mi', cls: 'bg-sage-mist text-sage' },
  { initials: 'Hà', cls: 'bg-stone text-umber' },
  { initials: 'Tú', cls: 'bg-sand text-ink' },
] as const;

const ROOM_ITEMS = [
  {
    name: 'Áo sơ mi lụa kem',
    image: '/assets/studio/hero_ivory_shirt.png',
  },
  {
    name: 'Quần tây suông đen',
    image: '/assets/sample_garments/pants_black_trousers.jpg',
  },
  {
    name: 'Giày sneaker trắng',
    image: '/assets/sample_garments/shoes_white_sneakers.jpg',
  },
] as const;

const ROOM_REACTIONS = ['Yêu thích', 'Rất hợp', 'Đổi món'] as const;

function ChapterLabel({ num, label }: { num: string; label: string }) {
  return (
    <p className="mb-5 flex items-center gap-3 text-sm font-semibold uppercase tracking-[0.12em] text-ink">
      <span className="font-serif text-2xl font-semibold normal-case tracking-normal text-terra-ink tabular-nums">
        {num}
      </span>
      <span className="h-[1.5px] w-9 bg-terra/60" aria-hidden="true" />
      <span>{label}</span>
    </p>
  );
}

export function LandingPage() {
  const { user } = useAuth();
  const prefersReduced = useReducedMotion();
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [selectedDayIndex, setSelectedDayIndex] = useState(2);
  const [roomVotes, setRoomVotes] = useState<Record<number, string>>({ 0: 'Rất hợp' });

  const activeDay = WEEK_DAYS[selectedDayIndex];
  const isRainy = activeDay.weather === 'rain';
  const primaryAppPath = user ? '/app/closet' : '/login';

  return (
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

          <nav aria-label="Điều hướng trang chủ" className="hidden items-center gap-8 text-sm text-umber md:flex">
            {NAV_LINKS.map((item) => (
              <a
                key={item.href}
                href={item.href}
                className="transition-colors hover:text-ink no-underline text-umber"
              >
                {item.label}
              </a>
            ))}
          </nav>

          <div className="flex items-center gap-3">
            {!user && (
              <Link
                to="/login"
                className="hidden min-h-[44px] items-center px-3 text-sm font-medium text-umber transition-colors hover:text-ink sm:inline-flex no-underline"
              >
                Đăng nhập
              </Link>
            )}
            <Link to={primaryAppPath} className="btn-primary !px-5">
              {user ? 'Vào tủ đồ' : 'Mở tủ đồ'}
            </Link>

            <button
              type="button"
              onClick={() => setMobileMenuOpen((prev) => !prev)}
              aria-expanded={mobileMenuOpen}
              aria-label={mobileMenuOpen ? 'Đóng menu điều hướng' : 'Mở menu điều hướng'}
              className="inline-flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-surface text-ink md:hidden cursor-pointer"
            >
              {mobileMenuOpen ? <X className="h-5 w-5" aria-hidden="true" /> : <Menu className="h-5 w-5" aria-hidden="true" />}
            </button>
          </div>
        </div>

        {/* Mobile Navigation Drawer */}
        {mobileMenuOpen && (
          <nav
            aria-label="Menu di động"
            className="border-t border-sand bg-alabaster px-5 py-4 md:hidden"
          >
            <div className="flex flex-col gap-1">
              {NAV_LINKS.map((item) => (
                <a
                  key={item.href}
                  href={item.href}
                  onClick={() => setMobileMenuOpen(false)}
                  className="flex min-h-[44px] items-center rounded-xl px-3 text-[15px] font-medium text-ink no-underline hover:bg-stone"
                >
                  {item.label}
                </a>
              ))}
              {!user && (
                <Link
                  to="/login"
                  onClick={() => setMobileMenuOpen(false)}
                  className="flex min-h-[44px] items-center rounded-xl px-3 text-[15px] font-medium text-terra-ink no-underline hover:bg-stone"
                >
                  Đăng nhập tài khoản
                </Link>
              )}
            </div>
          </nav>
        )}
      </header>

      <main id="main-content">
        {/* Hero */}
        <section className="mx-auto grid max-w-[1320px] items-center gap-12 px-5 pb-20 pt-12 sm:px-6 lg:grid-cols-[1fr_1.05fr] lg:px-10 lg:pb-24 lg:pt-20">
          <motion.div
            initial={prefersReduced ? false : { opacity: 0, y: 12 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.45, ease: [0.22, 1, 0.36, 1] }}
          >
            <span className="inline-flex items-center gap-2 rounded-full border border-terra/30 bg-terra-wash px-4 py-1.5 text-xs font-medium text-terra-ink">
              <span className="h-1.5 w-1.5 rounded-full bg-terra" aria-hidden="true" />
              Trợ lý tủ đồ thông minh
            </span>

            <h1 className="mt-7 text-[40px] leading-[1.08] text-ink sm:text-5xl md:text-6xl xl:text-[70px]">
              Mặc đẹp mỗi sáng, từ chính <em className="italic text-terra">tủ đồ</em> của bạn.
            </h1>

            <p className="mt-6 max-w-xl text-base font-normal leading-relaxed text-umber sm:text-lg">
              Chụp một lần, ClosetMind gợi ý phối đồ hợp thời tiết và hợp dáng mỗi ngày, đồng bộ liền mạch trên cả điện thoại và trình duyệt.
            </p>

            <div className="mt-8 flex flex-wrap gap-3">
              <Link to={primaryAppPath} className="btn-primary">
                {user ? 'Mở tủ đồ của bạn' : 'Mở tủ đồ ngay'}
                <ArrowRight className="h-4 w-4" aria-hidden="true" />
              </Link>
              <a href="#tai-android" className="btn-secondary">
                Xem bản Android
              </a>
            </div>

            <dl className="mt-12 grid grid-cols-1 gap-6 border-t border-sand pt-6 sm:grid-cols-3 sm:gap-8">
              {PILLARS.map((pillar) => (
                <div key={pillar.label}>
                  <dt className="font-serif text-2xl text-ink">{pillar.value}</dt>
                  <dd className="m-0 mt-1 text-xs text-umber">{pillar.label}</dd>
                </div>
              ))}
            </dl>
          </motion.div>

          <motion.div
            initial={prefersReduced ? false : { opacity: 0, y: 16 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.5, delay: 0.08, ease: [0.22, 1, 0.36, 1] }}
            className="grid grid-cols-1 gap-4 sm:grid-cols-[1fr_200px] md:grid-cols-[1fr_220px]"
          >
            <div className="relative">
              <div className="overflow-hidden rounded-[28px] border border-sand bg-stone">
                <img
                  src="/assets/studio/hero.png"
                  alt="Người mẫu mặc áo sơ mi lụa trắng kem và quần tây xếp ly ống suông trong studio"
                  className="aspect-[4/5] w-full object-cover object-top"
                />
              </div>
              <div className="absolute bottom-4 left-4 inline-flex items-center gap-2 rounded-full border border-sand bg-surface/95 px-4 py-2 text-xs font-medium text-ink shadow-xs">
                <Sun className="h-3.5 w-3.5 text-terra-ink" aria-hidden="true" />
                <span>TP.HCM · 29°C · Nắng nhẹ</span>
              </div>
            </div>

            <div className="grid grid-cols-2 gap-4 sm:flex sm:flex-col sm:justify-center">
              {HERO_GARMENTS.map((garment) => (
                <div
                  key={garment.name}
                  className="rounded-2xl border border-sand bg-surface p-3"
                >
                  <div className="aspect-square overflow-hidden rounded-xl bg-stone">
                    <img
                      src={garment.image}
                      alt={garment.name}
                      className="h-full w-full object-cover"
                    />
                  </div>
                  <p className="m-0 mt-3 px-1 text-sm font-medium text-ink">{garment.name}</p>
                  <p className="m-0 px-1 text-xs text-umber">Trong tủ đồ của bạn</p>
                </div>
              ))}
            </div>
          </motion.div>
        </section>

        {/* Chapter 01: Thử đồ AI */}
        <section id="thu-do" className="border-y border-sand bg-surface">
          <div className="mx-auto grid max-w-[1320px] items-center gap-12 px-5 py-20 sm:px-6 lg:grid-cols-2 lg:gap-16 lg:px-10 lg:py-24">
            <BeforeAfterCompare />
            <div className="max-w-lg">
              <ChapterLabel num="01" label="Thử đồ AI" />
              <h2 className="text-3xl leading-tight text-ink sm:text-4xl md:text-5xl">
                Thử đồ AI chân thực trước khi xuống phố
              </h2>
              <p className="mt-6 leading-relaxed text-umber">
                Chọn một bức ảnh toàn thân và ghép thử từng món từ tủ đồ. Chỉ sau vài giây, bạn thấy ngay phom dáng, màu vải và độ rủ thực tế. Kéo thanh trượt để so sánh trước và sau.
              </p>
              <ul className="mt-8 space-y-4 border-t border-sand pt-6 text-sm">
                {[
                  'Chọn món đồ có sẵn trong tủ của bạn hoặc bộ đồ mẫu',
                  'Quan sát rõ phom dáng, độ dài tay áo và tỷ lệ tổng thể',
                  'Lưu lại bộ ưng ý để mặc ngay vào sáng hôm sau',
                ].map((bullet) => (
                  <li key={bullet} className="flex items-start gap-3 text-umber">
                    <span className="mt-2 h-1.5 w-1.5 shrink-0 rounded-full bg-terra" aria-hidden="true" />
                    <span>{bullet}</span>
                  </li>
                ))}
              </ul>
              <span className="mt-8 inline-flex items-center gap-2 rounded-full border border-sage/25 bg-sage-mist px-4 py-2 text-xs font-medium text-sage">
                <Lock className="h-3.5 w-3.5" aria-hidden="true" />
                Ảnh cá nhân được bảo vệ riêng tư
              </span>
            </div>
          </div>
        </section>

        {/* Chapter 02: Lịch tuần */}
        <section id="lich-tuan" className="mx-auto grid max-w-[1320px] items-center gap-12 px-5 py-20 sm:px-6 lg:grid-cols-2 lg:gap-16 lg:px-10 lg:py-24">
          <div className="max-w-lg lg:order-1">
            <ChapterLabel num="02" label="Lịch tuần" />
            <h2 className="text-3xl leading-tight text-ink sm:text-4xl md:text-5xl">
              Lịch phối đồ cả tuần theo thời tiết
            </h2>
            <p className="mt-6 leading-relaxed text-umber">
              Mỗi đầu tuần, ClosetMind sắp sẵn bảy bộ đồ theo dự báo nắng mưa từng ngày. Ngày nắng thoáng nhẹ, ngày mưa gọn gàng, hạn chế lặp lại món chính giữa các ngày liền kề.
            </p>
            <div className="mt-8 flex flex-wrap gap-8 border-t border-sand pt-6 text-sm text-umber">
              <div>
                <p className="m-0 font-serif text-3xl text-ink tabular-nums">7</p>
                <p className="m-0 mt-1">bộ đồ khác nhau mỗi tuần</p>
              </div>
              <div>
                <p className="m-0 font-serif text-3xl text-ink">Linh hoạt</p>
                <p className="m-0 mt-1">đổi từng ngày không phá cả tuần</p>
              </div>
            </div>
          </div>

          <div className="rounded-[28px] border border-sand bg-surface p-5 sm:p-7 lg:order-0">
            <div className="grid grid-cols-7 gap-1.5 sm:gap-2" role="tablist" aria-label="Chọn ngày trong tuần">
              {WEEK_DAYS.map((day, idx) => {
                const selected = idx === selectedDayIndex;
                return (
                  <button
                    key={day.short}
                    type="button"
                    role="tab"
                    aria-selected={selected}
                    onClick={() => setSelectedDayIndex(idx)}
                    className={`min-h-[76px] rounded-2xl border px-1 py-2.5 text-center transition-colors cursor-pointer ${
                      selected
                        ? 'border-espresso bg-espresso text-alabaster'
                        : 'border-sand bg-alabaster text-ink hover:bg-stone'
                    }`}
                  >
                    <span className="block text-xs font-medium">{day.short}</span>
                    <span className="mt-0.5 block text-base font-medium tabular-nums sm:text-lg">
                      {day.date}
                    </span>
                    <span className="mt-0.5 block text-xs font-medium tabular-nums">{day.temp}</span>
                    <span
                      aria-hidden="true"
                      className={`mx-auto mt-1.5 block h-1.5 w-1.5 rounded-full ${
                        day.weather === 'rain' ? 'bg-sage' : 'bg-terra'
                      }`}
                    />
                  </button>
                );
              })}
            </div>

            <div className="mt-3 flex items-center gap-4 text-xs text-umber">
              <span className="inline-flex items-center gap-1.5">
                <span className="h-1.5 w-1.5 rounded-full bg-terra" aria-hidden="true" />
                Nắng nhẹ
              </span>
              <span className="inline-flex items-center gap-1.5">
                <span className="h-1.5 w-1.5 rounded-full bg-sage" aria-hidden="true" />
                Có mưa
              </span>
            </div>

            <motion.div
              key={activeDay.short}
              initial={prefersReduced ? false : { opacity: 0.45 }}
              animate={{ opacity: 1 }}
              transition={{ duration: 0.22 }}
              className="mt-6 grid gap-5 sm:grid-cols-[1.08fr_1fr]"
            >
              {/* Lookbook Collage for selected day */}
              <div className="space-y-2">
                {activeDay.items.length >= 3 ? (
                  <div className="grid grid-cols-[1.25fr_1fr] gap-2.5">
                    <div className="row-span-2 aspect-[4/5] overflow-hidden rounded-2xl border border-sand bg-stone">
                      <img
                        src={activeDay.items[0].image}
                        alt={activeDay.items[0].name}
                        className="h-full w-full object-cover"
                      />
                    </div>
                    <div className="aspect-square overflow-hidden rounded-2xl border border-sand bg-stone">
                      <img
                        src={activeDay.items[1].image}
                        alt={activeDay.items[1].name}
                        className="h-full w-full object-cover"
                      />
                    </div>
                    <div className="aspect-square overflow-hidden rounded-2xl border border-sand bg-stone">
                      <img
                        src={activeDay.items[2].image}
                        alt={activeDay.items[2].name}
                        className="h-full w-full object-cover"
                      />
                    </div>
                  </div>
                ) : (
                  <div className="grid grid-cols-2 gap-2.5">
                    {activeDay.items.map((item) => (
                      <div
                        key={item.name}
                        className="aspect-[4/5] overflow-hidden rounded-2xl border border-sand bg-stone"
                      >
                        <img
                          src={item.image}
                          alt={item.name}
                          className="h-full w-full object-cover"
                        />
                      </div>
                    ))}
                  </div>
                )}

                <p className="m-0 text-xs text-umber">
                  {activeDay.items.map((i) => i.name).join(' · ')}
                </p>
              </div>

              <div className="flex flex-col justify-between">
                <div>
                  <p className="m-0 text-xs text-umber">
                    {activeDay.full}, {activeDay.date} tháng 6 · {activeDay.temp} · {activeDay.occasion}
                  </p>
                  <p className="m-0 mt-1.5 font-serif text-2xl text-ink">{activeDay.title}</p>
                  <p className="m-0 mt-2 text-sm leading-relaxed text-umber">
                    {activeDay.reason}
                  </p>
                </div>

                <div className="mt-4 flex flex-wrap gap-2">
                  {activeDay.badges.map((badge, idx) => (
                    <span
                      key={badge}
                      className={`rounded-full border px-3 py-1 text-xs ${
                        badge === 'Hợp trời mưa'
                          ? 'border-sage/25 bg-sage-mist font-medium text-sage'
                          : idx === 1
                            ? 'border-terra/30 bg-terra-wash font-medium text-terra-ink'
                            : 'border-sand bg-stone text-ink'
                      }`}
                    >
                      {badge}
                    </span>
                  ))}
                  {!isRainy && (
                    <span className="rounded-full border border-sand bg-alabaster px-3 py-1 text-xs text-umber">
                      Thời tiết khô ráo
                    </span>
                  )}
                </div>
              </div>
            </motion.div>
          </div>
        </section>

        {/* Chapter 03: Phòng chung */}
        <section id="phong-chung" className="border-y border-sand bg-surface">
          <div className="mx-auto grid max-w-[1320px] items-center gap-12 px-5 py-20 sm:px-6 lg:grid-cols-[0.82fr_1.18fr] lg:gap-16 lg:px-10 lg:py-24">
            <div className="max-w-md">
              <ChapterLabel num="03" label="Phòng chung" />
              <h2 className="text-3xl leading-tight text-ink sm:text-4xl md:text-5xl">
                Hỏi ý bạn bè ngay trong phòng thử đồ chung
              </h2>
              <p className="mt-6 leading-relaxed text-umber">
                Tạo phòng chỉ với một mã 6 ký tự, chia sẻ để bạn bè cùng ghép món trực tiếp trên bảng phối đồ và bình chọn cho lựa chọn ưng ý nhất trước buổi hẹn.
              </p>
            </div>

            <div className="rounded-[28px] border border-sand bg-alabaster p-5 sm:p-8">
              <div className="flex flex-wrap items-center justify-between gap-4 border-b border-sand pb-5">
                <div>
                  <p className="m-0 text-xs text-umber">Mã phòng thử đồ</p>
                  <p className="m-0 font-serif text-3xl text-ink tabular-nums">CM84K2</p>
                </div>
                <div className="flex items-center gap-3">
                  <div className="flex -space-x-2" aria-hidden="true">
                    {ROOM_FRIENDS.map((friend) => (
                      <span
                        key={friend.initials}
                        className={`flex h-10 w-10 items-center justify-center rounded-full border-2 border-alabaster text-xs font-medium ${friend.cls}`}
                      >
                        {friend.initials}
                      </span>
                    ))}
                  </div>
                  <span className="text-xs text-umber">4 người đang cùng xem</span>
                </div>
              </div>

              <div className="mt-6 grid gap-4 sm:grid-cols-3">
                {ROOM_ITEMS.map((item, idx) => (
                  <div key={item.name} className="rounded-2xl border border-sand bg-surface p-3">
                    <div className="aspect-square overflow-hidden rounded-xl bg-stone">
                      <img
                        src={item.image}
                        alt={item.name}
                        className="h-full w-full object-cover"
                      />
                    </div>
                    <p className="m-0 mt-3 text-sm font-medium text-ink">{item.name}</p>
                    <div className="mt-3 flex flex-wrap gap-1.5">
                      {ROOM_REACTIONS.map((reaction) => {
                        const active = roomVotes[idx] === reaction;
                        const activeStyle =
                          reaction === 'Đổi món'
                            ? 'border-terra/35 bg-terra-wash text-terra-ink font-medium'
                            : 'border-sage/30 bg-sage-mist text-sage font-medium';
                        return (
                          <button
                            key={reaction}
                            type="button"
                            onClick={() => setRoomVotes((prev) => ({ ...prev, [idx]: reaction }))}
                            className={`min-h-[32px] rounded-full border px-2.5 py-1 text-xs font-medium transition-colors cursor-pointer ${
                              active ? activeStyle : 'border-sand bg-surface text-umber hover:bg-stone'
                            }`}
                          >
                            {reaction}
                          </button>
                        );
                      })}
                    </div>
                  </div>
                ))}
              </div>
            </div>
          </div>
        </section>

        {/* Chapter 04: Tủ đồ mẫu & Bản Android */}
        <section id="tai-android" className="mx-auto max-w-[1320px] px-5 py-20 sm:px-6 lg:px-10 lg:py-24">
          <div className="grid items-center gap-10 rounded-[32px] bg-espresso p-8 text-alabaster sm:p-12 lg:grid-cols-[1.25fr_1fr] lg:p-16">
            <div>
              <p className="mb-5 text-sm font-semibold uppercase tracking-[0.12em] text-alabaster">Chương 04</p>
              <h2 className="text-3xl leading-tight text-alabaster sm:text-4xl md:text-5xl">
                Trải nghiệm ngay với tủ đồ mẫu
              </h2>
              <p className="mt-5 max-w-lg text-base leading-relaxed text-sand/85">
                Chưa cần chụp ảnh đồ của mình. Mở ngay 2 bộ tủ đồ mẫu Nam &amp; Nữ chuẩn studio có sẵn trên Web để duyệt tủ đồ, đánh dấu yêu thích và đồng bộ chung tài khoản với ứng dụng Android.
              </p>
            </div>

            <div className="flex flex-col gap-3.5 lg:items-end">
              <Link
                to={primaryAppPath}
                className="inline-flex min-h-[48px] w-full items-center justify-center gap-2 rounded-full bg-alabaster px-7 py-3.5 text-sm font-medium text-ink no-underline transition-colors hover:bg-surface sm:w-80"
              >
                {user ? 'Vào tủ đồ của bạn' : 'Mở tủ đồ mẫu trên Web'}
                <ArrowRight className="h-4 w-4" aria-hidden="true" />
              </Link>

              <div className="flex w-full items-start gap-3 rounded-2xl border border-sand/25 bg-surface/5 px-4 py-3.5 sm:w-80">
                <Smartphone className="mt-0.5 h-4 w-4 shrink-0 text-terra" aria-hidden="true" />
                <div className="text-xs leading-relaxed text-sand/85">
                  <p className="m-0 font-medium text-alabaster">
                    Ứng dụng Android (tách nền ảnh trực tiếp trên máy)
                  </p>
                  <p className="m-0 mt-0.5 text-sand/70">
                    Bản cài APK đang hoàn thiện ở vòng đóng gói cuối.
                  </p>
                </div>
              </div>
            </div>
          </div>
        </section>
      </main>

      {/* Footer */}
      <footer className="border-t border-sand bg-alabaster">
        <div className="mx-auto flex max-w-[1320px] flex-wrap items-center justify-between gap-4 px-5 py-8 text-sm text-umber sm:px-6 lg:px-10">
          <Link to="/" className="font-serif text-xl text-ink no-underline">
            ClosetMind
          </Link>
          <nav aria-label="Liên kết chân trang" className="flex flex-wrap gap-6">
            <a href="#thu-do" className="text-umber no-underline hover:text-ink">
              Thử đồ AI
            </a>
            <a href="#lich-tuan" className="text-umber no-underline hover:text-ink">
              Lịch tuần
            </a>
            <a href="#phong-chung" className="text-umber no-underline hover:text-ink">
              Phòng chung
            </a>
            <Link to="/login" className="text-umber no-underline hover:text-ink">
              Đăng nhập
            </Link>
          </nav>
          <span>© 2026 ClosetMind</span>
        </div>
      </footer>
    </div>
  );
}
