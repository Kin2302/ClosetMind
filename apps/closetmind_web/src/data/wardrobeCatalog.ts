export const ALL_CATEGORY = 'all' as const;

export const FILTER_CATEGORIES = [
  ALL_CATEGORY,
  'top',
  'pants',
  'skirt',
  'dress',
  'outerwear',
  'shoes',
  'accessory',
] as const;

export const EDITABLE_CATEGORIES = [
  'top',
  'pants',
  'skirt',
  'dress',
  'outerwear',
  'shoes',
  'accessory',
] as const;

export const CATEGORY_LABELS: Record<string, string> = {
  [ALL_CATEGORY]: 'Tất cả',
  top: 'Áo',
  pants: 'Quần',
  skirt: 'Chân váy',
  dress: 'Váy liền',
  outerwear: 'Áo khoác',
  shoes: 'Giày',
  accessory: 'Phụ kiện',
  unknown: 'Khác',
};

export const COLOR_LABELS: Record<string, string> = {
  black: 'Đen',
  white: 'Trắng',
  gray: 'Xám',
  beige: 'Be',
  brown: 'Nâu',
  red: 'Đỏ',
  orange: 'Cam',
  yellow: 'Vàng',
  green: 'Xanh lá',
  blue: 'Xanh dương',
  purple: 'Tím',
  pink: 'Hồng',
  other: 'Khác',
};

export const COLOR_SWATCHES: Record<string, string> = {
  black: '#1C1917',
  white: '#FAF8F5',
  gray: '#78716C',
  beige: '#D6C7B2',
  brown: '#7B4F32',
  red: '#B33A3A',
  orange: '#C67D4B',
  yellow: '#D4A745',
  green: '#4B6F50',
  blue: '#2D4A6A',
  purple: '#6B537B',
  pink: '#C98B96',
  other: '#A8A29E',
};

export const PATTERN_LABELS: Record<string, string> = {
  solid: 'Trơn',
  striped: 'Kẻ sọc',
  plaid: 'Caro',
  polka_dot: 'Chấm bi',
  floral: 'Hoa',
  graphic: 'Hình in',
  other: 'Họa tiết khác',
};

export const FIT_LABELS: Record<string, string> = {
  slim: 'Ôm gọn',
  regular: 'Vừa vặn',
  relaxed: 'Thoải mái',
  oversized: 'Oversize',
};

export const FORMALITY_LABELS: Record<string, string> = {
  casual: 'Thường ngày',
  smart_casual: 'Lịch sự thoải mái',
  formal: 'Trang trọng',
};

export const WEATHER_WEIGHT_LABELS: Record<string, string> = {
  light: 'Mỏng nhẹ / mát',
  medium: 'Độ dày vừa',
  heavy: 'Dày / giữ ấm',
};

export const OCCASION_LABELS: Record<string, string> = {
  study: 'Đi học',
  work: 'Đi làm',
  casual: 'Đi chơi',
  date: 'Hẹn hò',
  formal_event: 'Dự tiệc',
  active: 'Thể thao',
  cultural: 'Lễ chùa / Văn hóa',
};

export function categoryLabel(code: string): string {
  return CATEGORY_LABELS[code] ?? 'Khác';
}

export function colorLabel(code: string): string {
  return COLOR_LABELS[code] ?? 'Khác';
}

export function colorSwatch(code: string): string {
  return COLOR_SWATCHES[code] ?? '#A8A29E';
}

export function patternLabel(code: string | null | undefined): string | null {
  return code ? (PATTERN_LABELS[code] ?? null) : null;
}

export function fitLabel(code: string | null | undefined): string | null {
  return code ? (FIT_LABELS[code] ?? null) : null;
}

export function formalityLabel(code: string | null | undefined): string | null {
  return code ? (FORMALITY_LABELS[code] ?? null) : null;
}

export function weatherWeightLabel(code: string | null | undefined): string | null {
  return code ? (WEATHER_WEIGHT_LABELS[code] ?? null) : null;
}

export function occasionLabel(code: string): string {
  return OCCASION_LABELS[code] ?? code;
}

const vndFormatter = new Intl.NumberFormat('vi-VN');

export function formatVnd(amount: number): string {
  return `${vndFormatter.format(amount)} ₫`;
}

export function formatLastWorn(lastWornAt: Date | null | undefined, now: Date = new Date()): string {
  if (!lastWornAt) return 'Chưa mặc lần nào';
  const diffDays = Math.floor((now.getTime() - lastWornAt.getTime()) / (1000 * 60 * 60 * 24));
  if (diffDays <= 0) return 'Mặc hôm nay';
  if (diffDays === 1) return 'Mặc hôm qua';
  return `Mặc ${diffDays} ngày trước`;
}
