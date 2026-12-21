import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { randomBytes } from 'node:crypto';
import { Database, PgError, pgErrorCode } from '../database/database.module';
import { fetchZones } from '../zones/zone-rows';
import { isValidIdentifier } from './identifiers';
import { CreateTrackerDto, TrackerDto } from './trackers.dto';

/** Évite qu'un seul compte remplisse la base. */
export const MAX_TRACKERS_PER_USER = 50;

interface TrackerRow {
  id: string;
  name: string;
  type: TrackerDto['type'];
  protocol: TrackerDto['protocol'];
  identifier: string;
  role: TrackerDto['role'];
  recorded_at: Date | null;
  lat: number | null;
  lng: number | null;
  speed_kmh: number | null;
  heading: number | null;
  battery: number | null;
  return_by: Date | null;
  night_from: string | null;
  night_until: string | null;
  night_move_m: number | null;
  speed_limit_kmh: number | null;
  silence_minutes: number | null;
  battery_min_pct: number | null;
  herd_id: string | null;
  stolen: boolean;
  still_minutes: number | null;
  device_seen_at: Date | null;
  zone_lat: number | null;
  zone_lng: number | null;
  radius_m: number | null;
  is_violated: boolean | null;
}

const SELECT_TRACKERS = `
  select t.id, t.name, t.type, t.protocol, t.identifier, m.role,
         lp.recorded_at,
         extensions.st_y(lp.location::extensions.geometry) as lat,
         extensions.st_x(lp.location::extensions.geometry) as lng,
         lp.speed_kmh, lp.heading, lp.battery, t.return_by,
         to_char(t.night_from, 'HH24:MI') as night_from,
         to_char(t.night_until, 'HH24:MI') as night_until, t.night_move_m,
         t.speed_limit_kmh, t.silence_minutes, t.battery_min_pct, t.herd_id, t.still_minutes,
         t.device_seen_at,
         exists (select 1 from public.theft_reports r
                 where r.tracker_id = t.id and r.status = 'stolen') as stolen,
         extensions.st_y(g.center::extensions.geometry) as zone_lat,
         extensions.st_x(g.center::extensions.geometry) as zone_lng,
         g.radius_m, g.is_violated
  from public.trackers t
  join public.tracker_members m on m.tracker_id = t.id and m.user_id = $1
  left join public.last_positions lp on lp.tracker_id = t.id
  left join public.geofences g on g.tracker_id = t.id and g.is_active and g.is_primary`;

@Injectable()
export class TrackersService {
  constructor(private readonly db: Database) {}

  async list(userId: string): Promise<TrackerDto[]> {
    const rows = await this.db.query<TrackerRow>(`${SELECT_TRACKERS} order by t.created_at`, [
      userId,
    ]);
    const zones = await fetchZones(
      this.db,
      rows.map((r) => r.id),
    );
    return rows.map((row) => ({ ...toDto(row), zones: zones.get(row.id) ?? [] }));
  }

  async create(userId: string, dto: CreateTrackerDto): Promise<TrackerDto> {
    if (dto.type === 'person' && dto.consent !== true) {
      throw new BadRequestException(
        'Suivre une personne demande son accord : cochez la case de consentement.',
      );
    }
    const identifier = dto.protocol === 'phone' ? newPhoneIdentifier() : dto.identifier?.trim();
    if (dto.protocol !== 'phone' && (!identifier || !isValidIdentifier(dto.protocol, identifier))) {
      throw new BadRequestException('Numéro d’appareil incorrect, vérifiez chaque caractère.');
    }

    try {
      return await this.db.transaction(async (client) => {
        // Un compte créé avant la base n'a pas encore de profil.
        await client.query(
          'insert into public.profiles (id) values ($1) on conflict (id) do nothing',
          [userId],
        );
        // Verrouille le profil : deux créations simultanées ne dépassent pas
        // la limite.
        await client.query('select 1 from public.profiles where id = $1 for update', [userId]);
        const { rows: count } = await client.query<{ n: number }>(
          `select count(*)::int as n from public.tracker_members
           where user_id = $1 and role = 'owner'`,
          [userId],
        );
        if ((count[0]?.n ?? 0) >= MAX_TRACKERS_PER_USER) {
          throw new ForbiddenException(`Limite de ${MAX_TRACKERS_PER_USER} traceurs atteinte.`);
        }
        const { rows } = await client.query<{ id: string }>(
          `insert into public.trackers (name, type, protocol, identifier, created_by)
           values ($1, $2, $3, $4, $5) returning id`,
          [dto.name.trim(), dto.type, dto.protocol, identifier, userId],
        );
        const created = await client.query<TrackerRow>(`${SELECT_TRACKERS} where t.id = $2`, [
          userId,
          rows[0]!.id,
        ]);
        return { ...toDto(created.rows[0]!), zones: [] };
      });
    } catch (error) {
      if (pgErrorCode(error) === PgError.uniqueViolation) {
        throw new ConflictException('Cet appareil est déjà suivi.');
      }
      throw error;
    }
  }

  async remove(userId: string, trackerId: string): Promise<void> {
    const role = await this.roleOf(userId, trackerId);
    if (role !== 'owner') {
      throw new ForbiddenException('Seul le propriétaire peut retirer ce traceur.');
    }
    await this.db.query('delete from public.trackers where id = $1', [trackerId]);
  }

  /** Lève 404 si l'utilisateur n'est pas membre, 403 s'il n'est que lecteur. */
  async assertOwner(userId: string, trackerId: string): Promise<void> {
    if ((await this.roleOf(userId, trackerId)) !== 'owner') {
      throw new ForbiddenException('Seul le propriétaire peut modifier ce traceur.');
    }
  }

  /**
   * Rôle de l'utilisateur sur le traceur. Un traceur d'un autre compte
   * répond « introuvable », pour ne pas révéler qu'il existe.
   */
  async roleOf(userId: string, trackerId: string): Promise<TrackerDto['role']> {
    const rows = await this.db.query<{ role: TrackerDto['role'] }>(
      'select role from public.tracker_members where tracker_id = $1 and user_id = $2',
      [trackerId, userId],
    );
    const role = rows[0]?.role;
    if (!role) throw new NotFoundException('Traceur introuvable');
    return role;
  }
}

/** Code difficile à deviner : il identifie le téléphone auprès du serveur. */
function newPhoneIdentifier(): string {
  return `topp-${randomBytes(12).toString('base64url').replace(/[^A-Za-z0-9]/g, 'x')}`;
}

function toDto(row: TrackerRow): Omit<TrackerDto, 'zones'> {
  return {
    id: row.id,
    name: row.name,
    type: row.type,
    protocol: row.protocol,
    identifier: row.identifier,
    role: row.role,
    lastPosition:
      row.recorded_at && row.lat !== null && row.lng !== null
        ? {
            recordedAt: row.recorded_at.toISOString(),
            lat: row.lat,
            lng: row.lng,
            speedKmh: row.speed_kmh ?? 0,
            heading: row.heading ?? 0,
            battery: row.battery,
          }
        : null,
    geofence:
      row.zone_lat !== null && row.zone_lng !== null && row.radius_m !== null
        ? {
            lat: row.zone_lat,
            lng: row.zone_lng,
            radiusM: row.radius_m,
            isOutside: row.is_violated ?? false,
          }
        : null,
    returnBy: row.return_by?.toISOString() ?? null,
    herdId: row.herd_id,
    stolen: row.stolen,
    stillMinutes: row.still_minutes,
    deviceSeenAt: row.device_seen_at?.toISOString() ?? null,
    nightWatch:
      row.night_from && row.night_until && row.night_move_m
        ? { from: row.night_from, until: row.night_until, distanceM: row.night_move_m }
        : null,
    theftWatch:
      row.speed_limit_kmh === null && row.silence_minutes === null && row.battery_min_pct === null
        ? null
        : {
            speedLimitKmh: row.speed_limit_kmh,
            silenceMinutes: row.silence_minutes,
            batteryMinPct: row.battery_min_pct,
          },
  };
}
