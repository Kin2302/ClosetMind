import { useState } from 'react';
import { CloudRain, Sun } from 'lucide-react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { BlurFade, TiltSpotlightCard } from '../motion/AtelierMotion';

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
  meta: string;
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
    reason:
      'Tông kem và than chì giữ tổng thể thanh lịch cho sáng đầu tuần, chất vải nhẹ thoáng cho ngày nắng.',
    meta: 'Tông trung tính · Cân bằng phom · Công sở gọn gàng',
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
    reason:
      'Màu xanh navy kết hợp be sáng tạo cảm giác chỉn chu nhưng vẫn thoải mái suốt cả ngày nắng.',
    meta: 'Smart Casual · Tương phản dịu · Thoáng mát',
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
    reason:
      'Áo khoác dáng dài chắn gió mưa nhẹ, váy midi gọn gàng hạn chế bám nước khi di chuyển.',
    meta: 'Hợp trời mưa · Tông đất tự nhiên · Lớp khoác nhẹ',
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
    reason:
      'Phối nhiều lớp giữ ấm nhẹ trong phòng điều hòa và trời mưa, phom blazer tăng vẻ chuyên nghiệp.',
    meta: 'Hợp trời mưa · Chỉn chu công sở · Cân bằng phom',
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
    reason:
      'Áo sơ mi thả phom rộng cân bằng với chân váy chữ A gọn gàng, dễ chuyển từ văn phòng sang dạo tối.',
    meta: 'Cân bằng phom · Tông trung tính · Linh hoạt ngày tối',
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
    reason:
      'Combo tối giản mát nhẹ cho ngày cuối tuần nắng cao, chất liệu cotton thoáng và dễ vận động.',
    meta: 'Tối giản · Hợp ngày nắng · Thoải mái',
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
    reason:
      'Điểm nhấn kẻ sọc nhẹ kết hợp quần trơn tối màu giúp bộ đồ nổi bật vừa đủ trong buổi chiều mưa.',
    meta: 'Hợp trời mưa · Một điểm nhấn họa tiết · Nhẹ nhàng',
    items: [
      { name: 'Áo len mỏng kẻ sọc', image: '/assets/sample_garments/top_striped_knit.jpg' },
      { name: 'Quần tây suông đen', image: '/assets/sample_garments/pants_black_trousers.jpg' },
    ],
  },
];

export function WeeklyLookbookSection() {
  const prefersReduced = useReducedMotion();
  const [selectedDayIndex, setSelectedDayIndex] = useState(2);
  const activeDay = WEEK_DAYS[selectedDayIndex];
  const isRainy = activeDay.weather === 'rain';

  return (
    <section id="lich-tuan" className="bg-alabaster py-24 lg:py-28">
      <div className="mx-auto max-w-[1320px] px-5 sm:px-6 lg:px-10">
        {/* Top Magazine Header + Magnetic 7-Day Selector Strip */}
        <BlurFade className="flex flex-col justify-between gap-8 border-b border-sand pb-10 lg:flex-row lg:items-end">
          <div className="max-w-[540px]">
            <h2 className="font-serif text-[clamp(2rem,3.4vw,3rem)] leading-[1.12] font-medium tracking-[-0.02em] text-ink">
              Một tuần bảy bộ đồ, đọc theo thời tiết và lịch hẹn.
            </h2>
            <p className="mt-4 text-[16px] leading-[1.68] text-umber">
              Chạm từng ngày để xem cách AI kết hợp món đồ sẵn có, tránh trùng lặp và ưu tiên chất liệu hợp nắng mưa.
            </p>
          </div>

          <div
            role="tablist"
            aria-label="Chọn ngày xem gợi ý phối đồ trong tuần"
            className="inline-flex flex-wrap gap-1.5 rounded-2xl border border-sand bg-surface p-1.5"
          >
            {WEEK_DAYS.map((day, idx) => {
              const selected = idx === selectedDayIndex;
              return (
                <button
                  key={day.short}
                  type="button"
                  role="tab"
                  aria-selected={selected}
                  onClick={() => setSelectedDayIndex(idx)}
                  className={`relative flex min-h-[54px] min-w-[60px] flex-col items-center justify-center rounded-xl px-3 py-2 text-xs transition-colors duration-150 cursor-pointer active:scale-[0.97] ${
                    selected ? 'text-alabaster' : 'text-umber hover:text-ink'
                  }`}
                >
                  {selected && (
                    <motion.span
                      layoutId="landing-week-day-pill"
                      transition={{ type: 'spring', stiffness: 420, damping: 34 }}
                      className="absolute inset-0 rounded-xl bg-espresso"
                      aria-hidden="true"
                    />
                  )}
                  <span className="relative z-10 font-semibold">{day.short}</span>
                  <span className="relative z-10 mt-0.5 tabular-nums opacity-85">{day.temp}</span>
                </button>
              );
            })}
          </div>
        </BlurFade>

        {/* Wide Asymmetrical Editorial Lookbook Spread */}
        <div className="mt-10">
          <AnimatePresence mode="wait">
            <motion.div
              key={activeDay.short}
              initial={prefersReduced ? false : { opacity: 0, y: 8, filter: 'blur(3px)' }}
              animate={{ opacity: 1, y: 0, filter: 'blur(0px)' }}
              exit={prefersReduced ? undefined : { opacity: 0, y: -6, filter: 'blur(3px)' }}
              transition={{ duration: 0.24, ease: [0.23, 1, 0.32, 1] }}
              className="grid items-stretch gap-8 lg:grid-cols-[1.32fr_0.68fr]"
            >
              {/* Left: Editorial Outfit Collage with 3D Tilt & Studio Spotlight */}
              <div
                className={`grid gap-4 ${
                  activeDay.items.length === 2 ? 'sm:grid-cols-2' : 'sm:grid-cols-3'
                }`}
              >
                {activeDay.items.map((item, idx) => (
                  <TiltSpotlightCard
                    key={item.name}
                    className="group rounded-2xl border border-sand bg-surface p-3"
                  >
                    <div className="relative aspect-[3/4] overflow-hidden rounded-xl bg-stone">
                      <img
                        src={item.image}
                        alt={item.name}
                        className="h-full w-full object-cover transition-transform duration-500 ease-[cubic-bezier(0.23,1,0.32,1)] group-hover:scale-[1.03]"
                      />
                    </div>
                    <div className="mt-3 flex items-baseline justify-between gap-2 px-1">
                      <span className="text-sm font-medium text-ink">{item.name}</span>
                      <span className="text-[11px] text-umber tabular-nums">0{idx + 1}</span>
                    </div>
                  </TiltSpotlightCard>
                ))}
              </div>

              {/* Right: Clean Editorial Stylist Note */}
              <div className="flex flex-col justify-between rounded-2xl border border-sand bg-surface p-7 sm:p-8">
                <div>
                  <div className="flex items-center justify-between gap-3 border-b border-sand pb-4 text-xs text-umber">
                    <span className="font-semibold uppercase tracking-[0.12em] text-terra-ink">
                      {activeDay.full} · {activeDay.date} · {activeDay.occasion}
                    </span>
                    <span className="inline-flex items-center gap-1.5 font-medium text-ink tabular-nums">
                      {isRainy ? (
                        <CloudRain className="h-3.5 w-3.5 text-terra-ink" aria-hidden="true" />
                      ) : (
                        <Sun className="h-3.5 w-3.5 text-terra-ink" aria-hidden="true" />
                      )}
                      {activeDay.temp}
                    </span>
                  </div>

                  <h3 className="mt-6 font-serif text-2xl leading-snug font-medium text-ink sm:text-[28px]">
                    {activeDay.title}
                  </h3>

                  <p className="mt-4 text-[15px] leading-[1.7] text-umber">
                    {activeDay.reason}
                  </p>
                </div>

                <p className="mt-8 border-t border-sand pt-4 text-xs font-medium tracking-[0.04em] text-umber">
                  {activeDay.meta}
                </p>
              </div>
            </motion.div>
          </AnimatePresence>
        </div>
      </div>
    </section>
  );
}
