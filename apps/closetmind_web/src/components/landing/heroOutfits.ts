export interface HeroOutfit {
  id: string;
  romanNumeral: 'I' | 'II' | 'III';
  shortLabel: string;
  cardTitle: string;
  title: string;
  weather: 'sun' | 'rain';
  weatherLabel: string;
  occasion: string;
  modelImage: string;
  cardImage: string;
  accentHex: string;
}

export const HERO_OUTFITS: readonly HeroOutfit[] = [
  {
    id: 'office-ivory',
    romanNumeral: 'I',
    shortLabel: 'Thanh Lịch',
    cardTitle: 'Lá bài I · Thanh Lịch',
    title: 'Sơ mi lụa trắng kem & quần tây suông',
    weather: 'sun',
    weatherLabel: 'TP.HCM · 29°C · Nắng nhẹ',
    occasion: 'Đi làm',
    modelImage: '/assets/studio/hero_stage/outfit_1_ivory_silk.png',
    cardImage: '/assets/studio/hero.png',
    accentHex: '#C67D4B',
  },
  {
    id: 'meeting-blazer',
    romanNumeral: 'II',
    shortLabel: 'Đất Nung',
    cardTitle: 'Lá bài II · Đất Nung',
    title: 'Blazer đất nung & quần linen kem',
    weather: 'sun',
    weatherLabel: 'TP.HCM · 27°C · Mát nhẹ',
    occasion: 'Họp nhóm',
    modelImage: '/assets/studio/hero_stage/outfit_2_terra_blazer.png',
    cardImage: '/assets/studio/after.png',
    accentHex: '#B8643B',
  },
  {
    id: 'weekend-denim',
    romanNumeral: 'III',
    shortLabel: 'Tự Do',
    cardTitle: 'Lá bài III · Tự Do',
    title: 'Áo thun trắng & quần jeans ống suông',
    weather: 'sun',
    weatherLabel: 'TP.HCM · 31°C · Nắng đẹp',
    occasion: 'Cuối tuần',
    modelImage: '/assets/studio/hero_stage/outfit_4_weekend_denim.png',
    cardImage: '/assets/studio/before.png',
    accentHex: '#8C6A4E',
  },
] as const;

export function wrapOutfitIndex(index: number, length = HERO_OUTFITS.length): number {
  if (length <= 0) return 0;
  return ((index % length) + length) % length;
}

export function getFloatingCardAnchor(
  index: number,
  spread = 1,
): [number, number, number] {
  const s = Math.max(0.55, spread);
  switch (wrapOutfitIndex(index)) {
    case 0:
      return [-1.72 * s, 0.24, 0.24];
    case 1:
      return [1.72 * s, 0.56, 0.16];
    case 2:
    default:
      return [1.64 * s, -0.74, 0.36];
  }
}
