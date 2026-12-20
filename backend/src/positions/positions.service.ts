import { ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { Database } from '../database/database.module';
import { cleanPositions } from './position-rules';
import { PositionBatchDto, PositionBatchResultDto, PositionPointDto } from './positions.dto';

/** Un trajet affiché remonte au plus à 7 jours, en 5 000 points. */
export const MAX_HISTORY_MS = 7 * 24 * 3600_000;
export const MAX_HISTORY_POINTS = 5000;

@Injectable()
export class PositionsService {
  constructor(private readonly db: Database) {}

  /** Trajet d'un traceur dont l'utilisateur est membre, du plus ancien au plus récent. */
  async history(
    userId: string,
    trackerId: string,
    since: string | undefined,
    now = new Date(),
  ): Promise<PositionPointDto[]> {
    const member = await this.db.query(
      'select 1 from public.tracker_members where tracker_id = $1 and user_id = $2',
      [trackerId, userId],
    );
    if (member.length === 0) throw new NotFoundException('Traceur introuvable');

    const oldest = now.getTime() - MAX_HISTORY_MS;
    const requested = since ? new Date(since).getTime() : now.getTime() - 24 * 3600_000;
    const from = new Date(Math.max(oldest, requested));
    // Les points les plus récents d'abord, pour qu'une limite coupe le début.
    const rows = await this.db.query<{
      recorded_at: Date;
      lat: number;
      lng: number;
      speed_kmh: number;
      heading: number;
    }>(
      `select recorded_at,
              extensions.st_y(location::extensions.geometry) as lat,
              extensions.st_x(location::extensions.geometry) as lng,
              speed_kmh, heading
       from public.positions
       where tracker_id = $1 and recorded_at >= $2
       order by recorded_at desc
       limit $3`,
      [trackerId, from, MAX_HISTORY_POINTS],
    );
    return rows.reverse().map((r) => ({
      recordedAt: r.recorded_at.toISOString(),
      lat: r.lat,
      lng: r.lng,
      speedKmh: r.speed_kmh,
      heading: r.heading,
    }));
  }

  /**
   * Enregistre les positions envoyées par le téléphone suivi. Idempotent :
   * renvoyer le même lot après une coupure ne crée aucun doublon.
   */
  async record(
    userId: string,
    trackerId: string,
    batch: PositionBatchDto,
    now = new Date(),
  ): Promise<PositionBatchResultDto> {
    const rows = await this.db.query<{ role: string; protocol: string }>(
      `select m.role, t.protocol
       from public.tracker_members m
       join public.trackers t on t.id = m.tracker_id
       where m.tracker_id = $1 and m.user_id = $2`,
      [trackerId, userId],
    );
    const tracker = rows[0];
    if (!tracker) throw new NotFoundException('Traceur introuvable');
    if (tracker.role !== 'owner' || tracker.protocol !== 'phone') {
      throw new ForbiddenException(
        'Seul le téléphone suivi envoie ses positions ; les boîtiers passent par le serveur GPS.',
      );
    }

    const { valid, rejected } = cleanPositions(batch.positions, now);
    if (valid.length === 0) {
      return { accepted: 0, duplicates: batch.positions.length - rejected, rejected };
    }
    const inserted = await this.db.query<{ recorded_at: Date }>(
      `insert into public.positions
         (tracker_id, recorded_at, location, speed_kmh, heading, accuracy_m, battery, source)
       select $1, p.recorded_at,
              extensions.st_setsrid(extensions.st_makepoint(p.lng, p.lat), 4326)::extensions.geography,
              p.speed_kmh, p.heading, p.accuracy_m, p.battery, 'phone'
       from unnest($2::timestamptz[], $3::float8[], $4::float8[], $5::real[],
                   $6::real[], $7::real[], $8::smallint[])
         as p(recorded_at, lat, lng, speed_kmh, heading, accuracy_m, battery)
       on conflict (tracker_id, recorded_at) do nothing
       returning recorded_at`,
      [
        trackerId,
        valid.map((p) => p.recordedAt),
        valid.map((p) => p.lat),
        valid.map((p) => p.lng),
        valid.map((p) => p.speedKmh),
        valid.map((p) => p.heading),
        valid.map((p) => p.accuracyM),
        valid.map((p) => p.battery),
      ],
    );
    return {
      accepted: inserted.length,
      duplicates: batch.positions.length - rejected - inserted.length,
      rejected,
    };
  }
}
