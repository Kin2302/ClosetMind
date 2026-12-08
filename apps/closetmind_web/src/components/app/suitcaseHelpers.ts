import type { GarmentItem } from '../../data/sampleGarments';
import { COLOR_SWATCHES } from '../../data/wardrobeCatalog';

export type SuitcaseTagId = 'journey' | 'days' | 'packing' | 'room';

export type SuitcaseZone = 'main-stack' | 'left-outfit' | 'knit-roll' | 'accessory-pouch';

export interface FoldedGarmentVisual {
  id: string;
  name: string;
  category: string;
  colorHex: string;
  accentHex: string;
  pattern: string | null;
  zone: SuitcaseZone;
  checked: boolean;
}

export interface SuitcaseVisualMetrics {
  totalCount: number;
  checkedCount: number;
  progressPct: number;
  strapTightness: number;
}

const COLOR_ALIASES: Record<string, string> = {
  ...COLOR_SWATCHES,
  navy: '#253C59',
  olive: '#556547',
  cream: '#EDE3D2',
  ivory: '#F5EFE4',
  denim: '#3B5978',
  camel: '#B8895C',
  charcoal: '#363330',
  burgundy: '#6E2632',
  khaki: '#B6A584',
  tan: '#C39A6B',
  'trắng': COLOR_SWATCHES.white,
  'đen': COLOR_SWATCHES.black,
  'be': COLOR_SWATCHES.beige,
  'nâu': COLOR_SWATCHES.brown,
  'xám': COLOR_SWATCHES.gray,
  'xanh lá': COLOR_SWATCHES.green,
  'xanh rêu': '#556547',
  'xanh dương': COLOR_SWATCHES.blue,
  'xanh navy': '#253C59',
  'đỏ': COLOR_SWATCHES.red,
  'cam': COLOR_SWATCHES.orange,
  'vàng': COLOR_SWATCHES.yellow,
  'hồng': COLOR_SWATCHES.pink,
  'tím': COLOR_SWATCHES.purple,
};

const KNOWN_STAMP_CODES: Record<string, string> = {
  'da lat': 'DLI',
  'hoi an': 'HAN',
  'phu quoc': 'PQC',
  'sa pa': 'SAP',
  'sapa': 'SAP',
  'da nang': 'DAD',
  'nha trang': 'CXR',
  'hue': 'HUI',
  'ha noi': 'HAN',
  'hanoi': 'HAN',
  'tp hcm': 'SGN',
  'ho chi minh': 'SGN',
  'sai gon': 'SGN',
  'tokyo': 'TYO',
  'seoul': 'SEL',
  'paris': 'PAR',
  'bangkok': 'BKK',
  'singapore': 'SIN',
};

function stripDiacritics(input: string): string {
  return input
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[đĐ]/g, (m) => (m === 'đ' ? 'd' : 'D'));
}

export function resolveGarmentFabricColor(colors: readonly string[] | undefined): string {
  if (!colors || colors.length === 0) {
    return COLOR_SWATCHES.beige;
  }
  for (const raw of colors) {
    const normalized = raw.trim().toLowerCase();
    if (!normalized) continue;
    const direct = COLOR_ALIASES[normalized];
    if (direct) return direct;
    const stripped = stripDiacritics(normalized);
    if (COLOR_ALIASES[stripped]) return COLOR_ALIASES[stripped];
    if (/^#[0-9a-f]{6}$/i.test(normalized)) {
      return normalized.toUpperCase();
    }
  }
  return COLOR_SWATCHES.beige;
}

export function deriveFabricAccentHex(hex: string): string {
  const clean = hex.replace('#', '');
  if (!/^[0-9a-f]{6}$/i.test(clean)) {
    return '#C67D4B';
  }
  const r = parseInt(clean.slice(0, 2), 16);
  const g = parseInt(clean.slice(2, 4), 16);
  const b = parseInt(clean.slice(4, 6), 16);
  const lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255;

  // Light fabrics get a slightly warmer/darker fold edge; dark fabrics get a subtle warm lift
  const shift = lum > 0.62 ? -28 : 34;
  const clampByte = (v: number) => Math.max(0, Math.min(255, Math.round(v)));
  const nr = clampByte(r + shift);
  const ng = clampByte(g + shift);
  const nb = clampByte(b + shift);
  return `#${nr.toString(16).padStart(2, '0')}${ng.toString(16).padStart(2, '0')}${nb.toString(16).padStart(2, '0')}`.toUpperCase();
}

export function formatDestinationStampCode(destination: string): string {
  const normalized = stripDiacritics(destination)
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();

  if (!normalized) return 'TRV';
  if (KNOWN_STAMP_CODES[normalized]) {
    return KNOWN_STAMP_CODES[normalized];
  }

  const letters = normalized.replace(/[^a-z]/g, '');
  if (letters.length >= 3) {
    return letters.slice(0, 3).toUpperCase();
  }
  return (letters + 'XXX').slice(0, 3).toUpperCase();
}

export function computeSuitcaseVisualMetrics(
  packedItemIds: readonly string[],
  checkedItemIds: readonly string[],
): SuitcaseVisualMetrics {
  const totalCount = packedItemIds.length;
  if (totalCount === 0) {
    return {
      totalCount: 0,
      checkedCount: 0,
      progressPct: 0,
      strapTightness: 0.2,
    };
  }
  const packedSet = new Set(packedItemIds);
  let checkedCount = 0;
  for (const id of checkedItemIds) {
    if (packedSet.has(id)) {
      checkedCount += 1;
    }
  }
  const ratio = Math.max(0, Math.min(1, checkedCount / totalCount));
  return {
    totalCount,
    checkedCount,
    progressPct: Math.round(ratio * 100),
    strapTightness: Number((0.2 + ratio * 0.8).toFixed(3)),
  };
}

function toVisualItem(
  garment: GarmentItem,
  zone: SuitcaseZone,
  checkedSet: ReadonlySet<string>,
): FoldedGarmentVisual {
  const colorHex = resolveGarmentFabricColor(garment.colors);
  return {
    id: garment.id,
    name: garment.name,
    category: garment.category,
    colorHex,
    accentHex: deriveFabricAccentHex(colorHex),
    pattern: garment.pattern,
    zone,
    checked: checkedSet.has(garment.id),
  };
}

export function buildFoldedSuitcaseItems(
  packedItemIds: readonly string[],
  checkedItemIds: readonly string[],
  itemsById: ReadonlyMap<string, GarmentItem>,
  activeDayItemIds: readonly string[] = [],
): FoldedGarmentVisual[] {
  const checkedSet = new Set(checkedItemIds);
  const usedIds = new Set<string>();
  const result: FoldedGarmentVisual[] = [];

  // 1. Left compartment: up to 3 items from the currently selected day (or first packed items)
  const leftCandidates: GarmentItem[] = [];
  for (const id of activeDayItemIds) {
    const g = itemsById.get(id);
    if (g && g.category !== 'shoes' && g.category !== 'accessory' && !usedIds.has(g.id)) {
      leftCandidates.push(g);
      usedIds.add(g.id);
    }
    if (leftCandidates.length >= 3) break;
  }
  if (leftCandidates.length < 2) {
    for (const id of packedItemIds) {
      if (leftCandidates.length >= 3) break;
      const g = itemsById.get(id);
      if (g && g.category !== 'shoes' && g.category !== 'accessory' && !usedIds.has(g.id)) {
        leftCandidates.push(g);
        usedIds.add(g.id);
      }
    }
  }
  for (const g of leftCandidates) {
    result.push(toVisualItem(g, 'left-outfit', checkedSet));
  }

  // Remaining packed items for right/main zones
  const remaining: GarmentItem[] = [];
  for (const id of packedItemIds) {
    if (usedIds.has(id)) continue;
    const g = itemsById.get(id);
    if (g) remaining.push(g);
  }

  // 2. Accessory pouch: up to 2 shoes/accessories
  let pouchCount = 0;
  for (const g of remaining) {
    if (pouchCount >= 2) break;
    if (g.category === 'shoes' || g.category === 'accessory') {
      result.push(toVisualItem(g, 'accessory-pouch', checkedSet));
      usedIds.add(g.id);
      pouchCount += 1;
    }
  }

  // 3. Knit rolls: up to 3 outerwear/knits/tops
  let rollCount = 0;
  for (const g of remaining) {
    if (rollCount >= 3) break;
    if (usedIds.has(g.id)) continue;
    if (g.category === 'outerwear' || g.category === 'top') {
      result.push(toVisualItem(g, 'knit-roll', checkedSet));
      usedIds.add(g.id);
      rollCount += 1;
    }
  }

  // 4. Main folded stack: up to 5 remaining garments
  let stackCount = 0;
  for (const g of remaining) {
    if (stackCount >= 5) break;
    if (usedIds.has(g.id)) continue;
    result.push(toVisualItem(g, 'main-stack', checkedSet));
    usedIds.add(g.id);
    stackCount += 1;
  }

  // If main-stack has fewer than 3 items, pull from any unused packed items (or left candidates if tiny trip)
  if (stackCount === 0 && packedItemIds.length > 0) {
    for (const id of packedItemIds) {
      if (stackCount >= 3) break;
      const g = itemsById.get(id);
      if (g && g.category !== 'shoes' && g.category !== 'accessory') {
        result.push(toVisualItem(g, 'main-stack', checkedSet));
        stackCount += 1;
      }
    }
  }

  return result;
}
