import { BadRequestException, Injectable } from '@nestjs/common';
import { Database } from '../database/database.module';
import { GeofenceDto } from '../trackers/trackers.dto';
import { TrackersService } from '../trackers/trackers.service';
import { AlertDto, GeofenceInputDto, NightWatchDto, TheftWatchDto } from './safety.dto';

/** Une heure de retour se prévoit au plus 7 jours à l'avance. */
export const MAX_RETURN_MS = 7 * 24 * 3600_000;

const POINT =
  'extensions.st_setsrid(extensions.st_makepoint($2::float8, $3::float8), 4326)::extensions.geography';

/**
 * Zones, heures de retour, SOS et alertes. Les alertes de zone et de
 * non-retour sont créées par la base elle-même (voir la migration).
 */
@Injectable()
export class SafetyService {
  constructor(
    private readonly db: Database,
    private readonly trackers: TrackersService,
  ) {}

  async setGeofence(userId: string, trackerId: string, input: GeofenceInputDto): Promise<GeofenceDto> {
    await this.trackers.assertOwner(userId, trackerId);
    // L'état de départ suit la dernière position connue : placer une zone
    // ne déclenche pas d'alerte à lui seul.
    const rows = await this.db.query<{ is_violated: boolean }>(
      `insert into public.geofences
         (tracker_id, center, radius_m, is_active, is_primary, is_violated)
       values ($1, ${POINT}, $4::int, true, true,
               coalesce((select not extensions.st_dwithin(${POINT}, lp.location, $4)
                         from public.last_positions lp where lp.tracker_id = $1), false))
       on conflict (tracker_id) where is_primary do update
         set center = excluded.center, radius_m = excluded.radius_m,
             area = null, is_active = true, streak = 0,
             is_violated = excluded.is_violated
       returning is_violated`,
      [trackerId, input.lng, input.lat, input.radiusM],
    );
    return { lat: input.lat, lng: input.lng, radiusM: input.radiusM, isOutside: rows[0]!.is_violated };
  }

  async removeGeofence(userId: string, trackerId: string): Promise<void> {
    await this.trackers.assertOwner(userId, trackerId);
    await this.db.query('delete from public.geofences where tracker_id = $1 and is_primary', [trackerId]);
  }

  async setReturn(userId: string, trackerId: string, returnBy: string | null, now = new Date()): Promise<void> {
    await this.trackers.assertOwner(userId, trackerId);
    if (returnBy !== null) {
      const time = new Date(returnBy).getTime();
      if (time <= now.getTime() || time > now.getTime() + MAX_RETURN_MS) {
        throw new BadRequestException('L’heure de retour doit être dans les 7 prochains jours.');
      }
    }
    await this.db.query(
      'update public.trackers set return_by = $2, return_alerted = false where id = $1',
      [trackerId, returnBy],
    );
  }

  /** Surveillance de nuit, ou `null` pour l'arrêter. */
  async setNightWatch(userId: string, trackerId: string, watch: NightWatchDto | null): Promise<void> {
    await this.trackers.assertOwner(userId, trackerId);
    if (watch && watch.from === watch.until) {
      throw new BadRequestException('Le début et la fin de la nuit doivent être différents.');
    }
    await this.db.query(
      `update public.trackers set
         night_from = $2::time, night_until = $3::time, night_move_m = $4,
         night_anchor = null, night_of = null, night_streak = 0, night_alerted = false
       where id = $1`,
      [trackerId, watch?.from ?? null, watch?.until ?? null, watch?.distanceM ?? null],
    );
  }

  /** Protection contre le vol : chaque réglage changé repart d'un état calme. */
  async setTheftWatch(userId: string, trackerId: string, watch: TheftWatchDto): Promise<void> {
    await this.trackers.assertOwner(userId, trackerId);
    await this.db.query(
      `update public.trackers set
         speed_limit_kmh = $2, speed_streak = 0, speed_alerted = false,
         silence_minutes = $3, silence_alerted = false,
         battery_min_pct = $4, battery_alerted = false
       where id = $1`,
      [trackerId, watch.speedLimitKmh, watch.silenceMinutes, watch.batteryMinPct],
    );
  }

  /** Tout membre peut lancer un SOS : les autres membres le voient. */
  async sos(userId: string, trackerId: string): Promise<{ id: number }> {
    await this.trackers.roleOf(userId, trackerId);
    const rows = await this.db.query<{ id: string }>(
      `insert into public.alerts (tracker_id, kind, location, details)
       select $1, 'sos', lp.location, jsonb_build_object('by', $2::uuid)
       from (select 1) one
       left join public.last_positions lp on lp.tracker_id = $1
       returning id`,
      [trackerId, userId],
    );
    return { id: Number(rows[0]!.id) };
  }

  async alerts(userId: string, limit = 50): Promise<AlertDto[]> {
    const rows = await this.db.query<{
      id: string;
      tracker_id: string;
      kind: AlertDto['kind'];
      occurred_at: Date;
      zone_name: string | null;
      moved_m: string | null;
      speed_kmh: string | null;
      battery: string | null;
      last_seen: string | null;
      nearest_m: string | null;
      still_minutes: string | null;
      lat: number | null;
      lng: number | null;
    }>(
      `select a.id, a.tracker_id, a.kind, a.occurred_at, a.details->>'zone_name' as zone_name,
              a.details->>'moved_m' as moved_m, a.details->>'speed_kmh' as speed_kmh,
              a.details->>'battery' as battery, a.details->>'last_seen' as last_seen,
              a.details->>'nearest_m' as nearest_m, a.details->>'still_minutes' as still_minutes,
              extensions.st_y(a.location::extensions.geometry) as lat,
              extensions.st_x(a.location::extensions.geometry) as lng
       from public.alerts a
       join public.tracker_members m on m.tracker_id = a.tracker_id and m.user_id = $1
       order by a.occurred_at desc, a.id desc
       limit $2`,
      [userId, limit],
    );
    return rows.map((r) => ({
      id: Number(r.id),
      trackerId: r.tracker_id,
      kind: r.kind,
      occurredAt: r.occurred_at.toISOString(),
      zoneName: r.zone_name,
      movedM: r.moved_m === null ? null : Number(r.moved_m),
      speedKmh: r.speed_kmh === null ? null : Number(r.speed_kmh),
      battery: r.battery === null ? null : Number(r.battery),
      lastSeen: r.last_seen === null ? null : new Date(r.last_seen).toISOString(),
      nearestM: r.nearest_m === null ? null : Number(r.nearest_m),
      stillMinutes: r.still_minutes === null ? null : Number(r.still_minutes),
      lat: r.lat,
      lng: r.lng,
    }));
  }

  /** Utilisé par les tests : la base le fait toutes les 5 minutes. */
  async checkReturns(): Promise<number> {
    const rows = await this.db.query<{ n: number }>('select private.check_returns() as n');
    return rows[0]?.n ?? 0;
  }
}

