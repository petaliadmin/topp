import type { PositionDto } from './positions.dto';

/** Un téléphone hors ligne peut renvoyer des positions vieilles d'un mois. */
export const MAX_AGE_MS = 30 * 24 * 3600_000;
/** Tolère une horloge de téléphone légèrement en avance. */
export const MAX_FUTURE_MS = 5 * 60_000;

export interface CleanPosition {
  recordedAt: Date;
  lat: number;
  lng: number;
  speedKmh: number;
  heading: number;
  accuracyM: number | null;
  battery: number | null;
}

/**
 * Garde les positions plausibles. Une position refusée n'empêche pas les
 * autres d'être enregistrées : sinon une seule mauvaise valeur bloquerait la
 * file d'attente du téléphone pour toujours.
 */
export function cleanPositions(
  positions: readonly PositionDto[],
  now: Date,
): { valid: CleanPosition[]; rejected: number } {
  const valid: CleanPosition[] = [];
  const seen = new Set<number>();
  let rejected = 0;
  for (const p of positions) {
    const recordedAt = new Date(p.recordedAt);
    const time = recordedAt.getTime();
    const plausible =
      Number.isFinite(time) &&
      time >= now.getTime() - MAX_AGE_MS &&
      time <= now.getTime() + MAX_FUTURE_MS &&
      !(p.lat === 0 && p.lng === 0);
    if (!plausible) {
      rejected++;
      continue;
    }
    // Deux positions à la même milliseconde : la base n'en garde qu'une.
    if (seen.has(time)) continue;
    seen.add(time);
    valid.push({
      recordedAt,
      lat: p.lat,
      lng: p.lng,
      speedKmh: p.speedKmh ?? 0,
      heading: (p.heading ?? 0) % 360,
      accuracyM: p.accuracyM ?? null,
      battery: p.battery ?? null,
    });
  }
  return { valid, rejected };
}
