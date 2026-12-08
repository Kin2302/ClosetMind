import { Lock } from 'lucide-react';
import { BeforeAfterCompare } from './BeforeAfterCompare';
import { BlurFade, BorderBeam } from '../motion/AtelierMotion';

const TRYON_HIGHLIGHTS = [
  {
    index: '01',
    title: 'Giữ nguyên vóc dáng & ánh sáng thật',
    detail: 'Trang phục ôm theo dáng đứng và nếp gấp tự nhiên thay vì dán phẳng lên ảnh.',
  },
  {
    index: '02',
    title: 'Thử chéo ngay từ sào đồ cá nhân',
    detail: 'Chạm chọn một món trong tủ hoặc lấy trực tiếp từ bộ AI vừa gợi ý cho ngày mai.',
  },
  {
    index: '03',
    title: 'Xác nhận riêng tư trước mỗi lần gửi',
    detail: 'Ảnh chân dung lưu trên máy bạn và chỉ xử lý khi có sự đồng ý rõ ràng.',
  },
] as const;

export function TryOnShowcaseSection() {
  return (
    <section
      id="thu-do"
      className="relative overflow-hidden bg-studio py-24 text-alabaster lg:py-28"
    >
      {/* Subtle warm ambient studio spotlight */}
      <div
        aria-hidden="true"
        className="pointer-events-none absolute -left-24 top-1/2 h-[540px] w-[540px] -translate-y-1/2 rounded-full bg-[radial-gradient(circle,rgba(198,125,75,0.16)_0%,rgba(22,20,18,0)_72%)]"
      />

      <div className="relative mx-auto grid max-w-[1320px] items-center gap-12 px-5 sm:px-6 lg:grid-cols-[1.04fr_0.96fr] lg:gap-16 lg:px-10">
        <BlurFade className="flex w-full justify-center lg:justify-start">
          <div className="relative w-full max-w-[540px] rounded-[24px] p-px shadow-[0_30px_80px_-20px_rgba(0,0,0,0.72)]">
            <BorderBeam />
            <BeforeAfterCompare />
          </div>
        </BlurFade>

        <BlurFade delay={0.08} className="max-w-[520px]">
          <h2 className="font-serif text-[clamp(2rem,3.4vw,3rem)] leading-[1.12] font-medium tracking-[-0.02em] text-alabaster">
            Gương thử đồ AI giữ nguyên thần thái và ánh sáng thật.
          </h2>
          <p className="mt-5 text-[16px] leading-[1.7] text-champagne/80">
            Kéo thanh trượt trên gương để đối chiếu trực tiếp trước và sau khi ướm thử.
            Mọi đường nét vải, tỷ lệ vai áo và tông màu đều được tái hiện tự nhiên trước khi bạn quyết định mặc.
          </p>

          <dl className="mt-8 divide-y divide-champagne/15 border-y border-champagne/15">
            {TRYON_HIGHLIGHTS.map((item) => (
              <div key={item.index} className="grid grid-cols-[32px_1fr] gap-4 py-4">
                <dt className="font-serif text-sm text-brass tabular-nums">{item.index}</dt>
                <dd>
                  <p className="text-[15px] font-medium text-alabaster">{item.title}</p>
                  <p className="mt-1 text-sm leading-relaxed text-champagne/70">{item.detail}</p>
                </dd>
              </div>
            ))}
          </dl>

          <p className="mt-6 inline-flex items-center gap-2.5 text-sm text-champagne/85">
            <Lock className="h-4 w-4 shrink-0 text-brass" aria-hidden="true" />
            <span>Ảnh gốc của bạn chỉ gửi đi khi bạn bấm xác nhận thử đồ.</span>
          </p>
        </BlurFade>
      </div>
    </section>
  );
}
