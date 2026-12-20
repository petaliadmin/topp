import { cleanPositions, MAX_AGE_MS } from './position-rules';

const now = new Date('2026-12-19T12:00:00Z');
const at = (msAgo: number) => new Date(now.getTime() - msAgo).toISOString();

describe('cleanPositions', () => {
  it('garde les positions plausibles et compte les autres', () => {
    const { valid, rejected } = cleanPositions(
      [
        { recordedAt: at(60_000), lat: 14.79, lng: -16.92, speedKmh: 40 },
        { recordedAt: at(MAX_AGE_MS + 1), lat: 14.79, lng: -16.92 },
        { recordedAt: at(-10 * 60_000), lat: 14.79, lng: -16.92 },
        { recordedAt: at(2_000), lat: 0, lng: 0 },
      ],
      now,
    );
    expect(valid).toHaveLength(1);
    expect(valid[0]).toMatchObject({ speedKmh: 40, heading: 0, battery: null });
    expect(rejected).toBe(3);
  });

  it('ne garde qu’une position par instant', () => {
    const t = at(1_000);
    const { valid, rejected } = cleanPositions(
      [
        { recordedAt: t, lat: 14.7, lng: -17 },
        { recordedAt: t, lat: 14.8, lng: -17 },
      ],
      now,
    );
    expect(valid).toHaveLength(1);
    expect(rejected).toBe(0);
  });

  it('ramène un cap de 360° à 0°', () => {
    const { valid } = cleanPositions([{ recordedAt: at(1), lat: 14, lng: -17, heading: 360 }], now);
    expect(valid[0]?.heading).toBe(0);
  });
});
