import { ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { Database } from '../database/database.module';
import { cleanPositions } from './position-rules';
import { PositionBatchDto, PositionBatchResultDto } from './positions.dto';

@Injectable()
export class PositionsService {
  constructor(private readonly db: Database) {}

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
