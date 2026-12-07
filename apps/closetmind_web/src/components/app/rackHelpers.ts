export type DepthSlotOffset = -2 | -1 | 0 | 1 | 2;

export interface DepthStageSlot {
  index: number;
  offset: DepthSlotOffset;
}

export function getDepthStageSlots(
  total: number,
  activeIndex: number,
): DepthStageSlot[] {
  if (total <= 0) return [];
  const safeIndex = ((activeIndex % total) + total) % total;

  if (total === 1) {
    return [{ index: 0, offset: 0 }];
  }

  if (total === 2) {
    return [
      { index: safeIndex, offset: 0 },
      { index: (safeIndex + 1) % 2, offset: 1 },
    ];
  }

  if (total === 3 || total === 4) {
    const offsets: DepthSlotOffset[] = [-1, 0, 1];
    return offsets.map((offset) => ({
      index: (((safeIndex + offset) % total) + total) % total,
      offset,
    }));
  }

  const offsets: DepthSlotOffset[] = [-2, -1, 0, 1, 2];
  return offsets.map((offset) => ({
    index: (((safeIndex + offset) % total) + total) % total,
    offset,
  }));
}

export function formatRackCounter(activeIndex: number, total: number): string {
  if (total <= 0) return '00 / 00';
  const safeIndex = Math.max(0, Math.min(total - 1, activeIndex));
  return `${String(safeIndex + 1).padStart(2, '0')} / ${String(total).padStart(2, '0')}`;
}
