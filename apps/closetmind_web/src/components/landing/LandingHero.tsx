import { ArrowDownRight, ArrowRight } from 'lucide-react';
import { motion, useReducedMotion } from 'motion/react';
import { Hero3DStage } from './Hero3DStage';
import { Magnetic, ShimmerCta, TextReveal } from '../motion/AtelierMotion';

const PILLARS = [
  { value: 'Phối đồ cả tuần', label: 'Tự gợi ý theo nắng mưa và lịch hẹn của bạn' },
  { value: 'Ướm thử lên dáng', label: 'Xem trước bộ đồ trên ảnh thật trước khi mặc' },
  { value: 'Hỏi gu bạn thân', label: 'Mời bạn bè cùng bình chọn bộ đẹp nhất' },
] as const;

export function LandingHero({ primaryAppPath }: { primaryAppPath: string }) {
  const prefersReduced = useReducedMotion();

  return (
    <section className="mx-auto flex min-h-[calc(100vh-64px)] max-w-[1320px] items-center px-5 py-12 sm:px-6 lg:px-10 lg:py-16">
      <div className="grid w-full items-center gap-12 lg:grid-cols-[0.92fr_1.08fr] lg:gap-14">
        <div className="max-w-[540px]">
          <h1 className="font-serif text-[clamp(2.4rem,4.3vw,4rem)] leading-[1.15] font-medium tracking-[-0.02em] text-ink">
            <TextReveal
              text="Biến tủ đồ quen thuộc thành phong cách mới mỗi ngày."
              accentWord="mới"
            />
          </h1>

          <motion.p
            initial={prefersReduced ? false : { opacity: 0, y: 12 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.5, delay: 0.28, ease: [0.23, 1, 0.32, 1] }}
            className="mt-6 max-w-[46ch] text-[17px] leading-[1.68] text-umber"
          >
            Lưu lại quần áo bạn đang có để nhận gợi ý phối đồ hợp nắng mưa cả tuần,
            ướm thử ngay trên dáng mình và hỏi ý kiến bạn bè trong tích tắc.
          </motion.p>

          <motion.div
            initial={prefersReduced ? false : { opacity: 0, y: 12 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.5, delay: 0.36, ease: [0.23, 1, 0.32, 1] }}
            className="mt-8 flex flex-wrap items-center gap-3.5"
          >
            <Magnetic>
              <ShimmerCta to={primaryAppPath}>
                Mở tủ đồ của bạn
                <ArrowRight className="h-4 w-4" aria-hidden="true" />
              </ShimmerCta>
            </Magnetic>

            <a href="#thu-do" className="btn-secondary group">
              Xem gương thử đồ
              <ArrowDownRight
                className="h-4 w-4 text-umber transition-transform duration-150 group-hover:translate-x-0.5 group-hover:translate-y-0.5"
                aria-hidden="true"
              />
            </a>
          </motion.div>

          {/* Clean horizontal hairline typographic strip */}
          <motion.dl
            initial={prefersReduced ? false : { opacity: 0 }}
            animate={{ opacity: 1 }}
            transition={{ duration: 0.55, delay: 0.44, ease: [0.23, 1, 0.32, 1] }}
            className="mt-11 grid grid-cols-3 gap-6 border-t border-sand pt-6"
          >
            {PILLARS.map((item) => (
              <div key={item.value}>
                <dt className="font-serif text-lg font-medium text-ink sm:text-xl">
                  {item.value}
                </dt>
                <dd className="mt-1 text-xs leading-relaxed text-umber sm:text-[13px]">
                  {item.label}
                </dd>
              </div>
            ))}
          </motion.dl>
        </div>

        <motion.div
          initial={prefersReduced ? false : { opacity: 0, y: 16 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ duration: 0.6, delay: 0.14, ease: [0.23, 1, 0.32, 1] }}
        >
          <Hero3DStage />
        </motion.div>
      </div>
    </section>
  );
}
