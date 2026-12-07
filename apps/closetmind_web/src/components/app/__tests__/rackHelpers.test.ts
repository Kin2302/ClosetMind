import { describe, expect, it } from 'vitest';
import { formatRackCounter, getDepthStageSlots } from '../rackHelpers';

describe('ClosetRackStage depth helpers', () => {
  it('computes unique depth slots for 0, 1, 2, 3, 5, and 14 items with wraparound', () => {
    expect(getDepthStageSlots(0, 0)).toEqual([]);
    expect(getDepthStageSlots(1, 0)).toEqual([{ index: 0, offset: 0 }]);

    expect(getDepthStageSlots(2, 0)).toEqual([
      { index: 0, offset: 0 },
      { index: 1, offset: 1 },
    ]);
    expect(getDepthStageSlots(2, 1)).toEqual([
      { index: 1, offset: 0 },
      { index: 0, offset: 1 },
    ]);

    expect(getDepthStageSlots(3, 0)).toEqual([
      { index: 2, offset: -1 },
      { index: 0, offset: 0 },
      { index: 1, offset: 1 },
    ]);

    const fourteenAtStart = getDepthStageSlots(14, 0);
    expect(fourteenAtStart).toEqual([
      { index: 12, offset: -2 },
      { index: 13, offset: -1 },
      { index: 0, offset: 0 },
      { index: 1, offset: 1 },
      { index: 2, offset: 2 },
    ]);
    expect(new Set(fourteenAtStart.map((s) => s.index)).size).toBe(5);

    const fourteenAtEnd = getDepthStageSlots(14, 13);
    expect(fourteenAtEnd).toEqual([
      { index: 11, offset: -2 },
      { index: 12, offset: -1 },
      { index: 13, offset: 0 },
      { index: 0, offset: 1 },
      { index: 1, offset: 2 },
    ]);
  });

  it('formats zero-padded editorial rack counters', () => {
    expect(formatRackCounter(0, 14)).toBe('01 / 14');
    expect(formatRackCounter(13, 14)).toBe('14 / 14');
    expect(formatRackCounter(0, 1)).toBe('01 / 01');
    expect(formatRackCounter(0, 0)).toBe('00 / 00');
  });
});
