import { useState } from 'react';
import { ArrowRight, Smartphone, Users } from 'lucide-react';
import { motion } from 'motion/react';
import { BlurFade, Magnetic, ShimmerCta } from '../motion/AtelierMotion';

const ROOM_FRIENDS = [
  { initials: 'Ng', cls: 'bg-terra-wash text-terra-ink' },
  { initials: 'Mi', cls: 'bg-sage-mist text-sage' },
  { initials: 'Hà', cls: 'bg-stone text-umber' },
  { initials: 'Tú', cls: 'bg-sand text-ink' },
] as const;

const ROOM_ITEMS = [
  { name: 'Áo sơ mi lụa kem', image: '/assets/studio/hero_ivory_shirt.png', baseVotes: 3 },
  { name: 'Quần tây suông đen', image: '/assets/sample_garments/pants_black_trousers.jpg', baseVotes: 2 },
  { name: 'Giày sneaker trắng', image: '/assets/sample_garments/shoes_white_sneakers.jpg', baseVotes: 1 },
] as const;

const ROOM_REACTIONS = ['Yêu thích', 'Rất hợp', 'Đổi món'] as const;

export function SharedRoomAndFinalCta({ primaryAppPath }: { primaryAppPath: string }) {
  const [roomVotes, setRoomVotes] = useState<Record<number, string>>({ 0: 'Rất hợp' });

  return (
    <>
      {/* Shared Fitting Room — Flat Un-nested Editorial Board */}
      <section id="phong-chung" className="border-y border-sand bg-surface py-24 lg:py-28">
        <div className="mx-auto grid max-w-[1320px] items-start gap-12 px-5 sm:px-6 lg:grid-cols-[0.78fr_1.22fr] lg:gap-16 lg:px-10">
          <BlurFade className="max-w-[440px]">
            <h2 className="font-serif text-[clamp(2rem,3.4vw,3rem)] leading-[1.12] font-medium tracking-[-0.02em] text-ink">
              Phòng thay đồ chung để bạn bè cùng chọn đồ giúp bạn.
            </h2>
            <p className="mt-5 text-[16px] leading-[1.68] text-umber">
              Mở phòng bằng mã 6 ký tự, xếp các món đồ lên bảng và nhận bình chọn tức thì từ người thân trước khi chốt bộ cho buổi hẹn.
            </p>

            {/* Flat Room Header Strip */}
            <div className="mt-8 flex items-center justify-between gap-4 border-y border-sand py-4">
              <div>
                <p className="text-[11px] font-semibold uppercase tracking-[0.14em] text-terra-ink">
                  Phòng mẫu đang mở
                </p>
                <p className="mt-1 inline-flex items-center gap-2 font-serif text-xl font-medium text-ink tabular-nums">
                  <Users className="h-4 w-4 text-umber" aria-hidden="true" />
                  CM84K2
                </p>
              </div>

              <div className="flex -space-x-2" aria-label="4 thành viên đang xem">
                {ROOM_FRIENDS.map((friend) => (
                  <span
                    key={friend.initials}
                    className={`flex h-9 w-9 items-center justify-center rounded-full border-2 border-surface text-xs font-semibold ${friend.cls}`}
                  >
                    {friend.initials}
                  </span>
                ))}
              </div>
            </div>

            <p className="mt-4 text-sm text-umber">
              Chạm thử vào các lựa chọn bên cạnh để cảm nhận phản hồi bình chọn trực tiếp.
            </p>
          </BlurFade>

          {/* Flat 3-Column Garment Gallery Board (no nested cards) */}
          <BlurFade delay={0.08} className="grid gap-5 sm:grid-cols-3">
            {ROOM_ITEMS.map((item, idx) => {
              const selectedReaction = roomVotes[idx];
              const voteCount = item.baseVotes + (selectedReaction ? 1 : 0);

              return (
                <div
                  key={item.name}
                  className="flex flex-col rounded-2xl border border-sand bg-alabaster/70 p-4"
                >
                  <div className="aspect-square overflow-hidden rounded-xl bg-stone">
                    <img
                      src={item.image}
                      alt={item.name}
                      className="h-full w-full object-cover transition-transform duration-300 ease-[cubic-bezier(0.23,1,0.32,1)] hover:scale-[1.03]"
                    />
                  </div>

                  <div className="mt-3.5 flex items-baseline justify-between gap-2">
                    <p className="text-sm font-medium text-ink">{item.name}</p>
                    <span className="text-xs font-medium text-terra-ink tabular-nums">
                      {voteCount} chọn
                    </span>
                  </div>

                  <div className="mt-3 flex flex-wrap gap-1.5">
                    {ROOM_REACTIONS.map((reaction) => {
                      const active = selectedReaction === reaction;
                      return (
                        <motion.button
                          key={reaction}
                          type="button"
                          whileTap={{ scale: 0.94 }}
                          onClick={() =>
                            setRoomVotes((prev) => ({
                              ...prev,
                              [idx]: prev[idx] === reaction ? '' : reaction,
                            }))
                          }
                          aria-pressed={active}
                          className={`min-h-[38px] rounded-full border px-3 text-xs font-medium transition-colors duration-150 cursor-pointer ${
                            active
                              ? 'border-espresso bg-espresso text-alabaster'
                              : 'border-sand bg-surface text-umber hover:border-umber/40 hover:text-ink'
                          }`}
                        >
                          {reaction}
                        </motion.button>
                      );
                    })}
                  </div>
                </div>
              );
            })}
          </BlurFade>
        </div>
      </section>

      {/* Final Editorial Atelier Band */}
      <section id="tai-android" className="bg-alabaster py-24 lg:py-28">
        <div className="mx-auto max-w-[1320px] px-5 sm:px-6 lg:px-10">
          <BlurFade className="relative overflow-hidden rounded-[24px] bg-studio px-8 py-14 text-alabaster sm:px-14 lg:px-16 lg:py-20">
            <div
              aria-hidden="true"
              className="pointer-events-none absolute right-0 top-0 h-80 w-80 rounded-full bg-[radial-gradient(circle,rgba(198,125,75,0.2)_0%,rgba(22,20,18,0)_72%)]"
            />

            <div className="relative grid items-center gap-10 lg:grid-cols-[1.2fr_0.8fr]">
              <div>
                <h2 className="font-serif text-[clamp(2rem,3.6vw,3.1rem)] leading-[1.12] font-medium tracking-[-0.02em] text-alabaster">
                  Mở tủ đồ trên máy tính, mang theo gọn nhẹ trên điện thoại.
                </h2>
                <p className="mt-4 max-w-[52ch] text-[16px] leading-[1.68] text-champagne/80">
                  Trải nghiệm ngay trên trình duyệt với tủ đồ mẫu có sẵn để phối đồ, ướm thử trên gương AI và mời bạn bè góp ý.
                  Tủ đồ của bạn luôn tự động lưu gọn trên mọi thiết bị.
                </p>

                <div className="mt-8 flex flex-wrap items-center gap-4">
                  <Magnetic>
                    <ShimmerCta to={primaryAppPath} variant="ivory">
                      Bắt đầu ngay trên Web
                      <ArrowRight className="h-4 w-4" aria-hidden="true" />
                    </ShimmerCta>
                  </Magnetic>
                </div>
              </div>

              <div className="border-t border-champagne/15 pt-6 lg:border-l lg:border-t-0 lg:pl-10 lg:pt-0">
                <div className="flex items-start gap-3.5">
                  <Smartphone className="mt-0.5 h-5 w-5 shrink-0 text-brass" aria-hidden="true" />
                  <div>
                    <p className="text-sm font-medium text-alabaster">
                      Tiện lợi trên cả điện thoại lẫn máy tính
                    </p>
                    <p className="mt-1.5 text-sm leading-relaxed text-champagne/70">
                      Chụp thêm quần áo mới ngay bằng điện thoại, rồi mở màn hình lớn để sắp lịch mặc cả tuần và xếp vali thật thư thả.
                    </p>
                  </div>
                </div>
              </div>
            </div>
          </BlurFade>
        </div>
      </section>
    </>
  );
}
