import { DeviceFix } from './protocols/types';

/** Mêmes bornes que l'API (backend/src/positions/position-rules.ts). */
export const MAX_AGE_MS = 30 * 24 * 3600_000;
export const MAX_FUTURE_MS = 5 * 60_000;

/** Position prête à ranger, ou null si elle ne doit pas l'être. */
export function cleanFix(fix: DeviceFix, now: Date): DeviceFix | null {
  const time = fix.recordedAt.getTime();
  const plausible =
    fix.valid &&
    Number.isFinite(time) &&
    time >= now.getTime() - MAX_AGE_MS &&
    time <= now.getTime() + MAX_FUTURE_MS &&
    Number.isFinite(fix.lat) &&
    Number.isFinite(fix.lng) &&
    Math.abs(fix.lat) <= 90 &&
    Math.abs(fix.lng) <= 180 &&
    !(fix.lat === 0 && fix.lng === 0);
  if (!plausible) return null;
  const battery =
    fix.battery === undefined ? undefined : Math.round(Math.min(Math.max(fix.battery, 0), 100));
  return {
    ...fix,
    speedKmh: Math.min(Math.max(Number.isFinite(fix.speedKmh) ? fix.speedKmh : 0, 0), 400),
    heading: ((fix.heading % 360) + 360) % 360,
    battery,
  };
}

/** « 864895030123456 » → « …3456 » : les journaux ne gardent pas l'identifiant entier. */
export function maskIdentifier(identifier: string): string {
  return identifier.length <= 4 ? '…' : `…${identifier.slice(-4)}`;
}
