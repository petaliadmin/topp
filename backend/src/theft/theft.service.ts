import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { createHash, randomBytes } from 'node:crypto';
import { Database, PgError, pgErrorCode } from '../database/database.module';
import { TrackersService } from '../trackers/trackers.service';
import { renderTheftDocument, TheftDocumentData } from './theft-document';
import {
  CommunityAlertDto,
  ReportTheftDto,
  TheftReportDto,
  WatchDto,
  WatchInputDto,
} from './theft.dto';

const DOCUMENT_DAYS = 30;
const COMMUNITY_HOURS = 48;
const TOKEN = /^[A-Za-z0-9_-]{32}$/;
const MAX_SINCE_DAYS = 30;

/** Alertes qui marquent souvent le début d'un vol. */
const THEFT_SIGNS = ['speeding', 'night_movement', 'isolated', 'silent', 'left_zone', 'entered_zone'];

const TYPE_LABELS: Record<string, string> = {
  cattle: 'troupeau',
  animal: 'animal',
  moto: 'moto',
  car: 'voiture',
  truck: 'camion',
  boat: 'pirogue',
  parcel: 'colis',
  tractor: 'tracteur',
  person: 'personne',
};

const ALERT_LABELS: Record<string, string> = {
  left_zone: 'sortie de zone',
  entered_zone: 'entrée en zone interdite',
  sos: 'appel au secours',
  not_returned: 'pas rentré à l’heure',
  night_movement: 'déplacement de nuit',
  speeding: 'vitesse de véhicule',
  silent: 'appareil muet',
  low_battery: 'batterie faible',
  isolated: 'écarté du troupeau',
  immobile: 'immobile en journée',
  arrived: 'arrivée dans une zone',
};

const hash = (token: string) => createHash('sha256').update(token).digest();

interface ReportRow {
  id: string;
  tracker_id: string;
  status: 'stolen' | 'found';
  since: Date;
  reported_at: Date;
  found_at: Date | null;
  note: string | null;
  shared_with_community: boolean;
}

const toDto = (r: ReportRow): TheftReportDto => ({
  id: r.id,
  trackerId: r.tracker_id,
  status: r.status,
  since: r.since.toISOString(),
  reportedAt: r.reported_at.toISOString(),
  foundAt: r.found_at?.toISOString() ?? null,
  note: r.note,
  sharedWithCommunity: r.shared_with_community,
});

@Injectable()
export class TheftService {
  constructor(
    private readonly db: Database,
    private readonly trackers: TrackersService,
  ) {}

  async report(userId: string, trackerId: string, input: ReportTheftDto): Promise<TheftReportDto> {
    await this.trackers.assertOwner(userId, trackerId);
    const since = input.since ? new Date(input.since) : await this.defaultSince(trackerId);
    const now = Date.now();
    if (since.getTime() > now + 60_000 || since.getTime() < now - MAX_SINCE_DAYS * 86_400_000) {
      throw new BadRequestException('Le dernier moment sûr doit être dans les 30 derniers jours.');
    }
    try {
      return await this.db.transaction(async (client) => {
        const created = await client.query<ReportRow>(
          `insert into public.theft_reports (tracker_id, reported_by, since, note)
           values ($1, $2, least($3::timestamptz, now()), nullif(trim($4), ''))
           returning *`,
          [trackerId, userId, since.toISOString(), input.note ?? null],
        );
        let report = created.rows[0]!;
        if (input.shareCommunity) {
          const type = await client.query<{ type: string }>(
            'select type::text as type from public.trackers where id = $1',
            [trackerId],
          );
          const fallback = TYPE_LABELS[type.rows[0]?.type ?? ''] ?? 'animal';
          const shared = await client.query(
            `insert into public.community_alerts (report_id, area, label, heading, expires_at)
             select $1, private.blur(lp.location),
                    coalesce(h.head_count || ' ' || h.species, $3),
                    private.heading_name(
                      (select p.location from public.positions p
                       where p.tracker_id = $2 and p.recorded_at <= $4
                       order by p.recorded_at desc limit 1),
                      lp.location),
                    now() + make_interval(hours => ${COMMUNITY_HOURS})
             from public.last_positions lp
             join public.trackers t on t.id = lp.tracker_id
             left join public.herds h on h.id = t.herd_id
             where lp.tracker_id = $2`,
            [report.id, trackerId, fallback, report.since],
          );
          if (shared.rowCount === 1) {
            const updated = await client.query<ReportRow>(
              'update public.theft_reports set shared_with_community = true where id = $1 returning *',
              [report.id],
            );
            report = updated.rows[0]!;
          }
        }
        return toDto(report);
      });
    } catch (error) {
      if (pgErrorCode(error) === PgError.uniqueViolation) {
        throw new ConflictException('Un vol est déjà déclaré pour ce traceur.');
      }
      throw error;
    }
  }

  async list(userId: string): Promise<TheftReportDto[]> {
    const rows = await this.db.query<ReportRow>(
      `select r.* from public.theft_reports r
       join public.tracker_members m on m.tracker_id = r.tracker_id and m.user_id = $1
       order by r.reported_at desc limit 50`,
      [userId],
    );
    return rows.map(toDto);
  }

  async markFound(userId: string, reportId: string): Promise<TheftReportDto> {
    const trackerId = await this.trackerOf(reportId);
    await this.trackers.assertOwner(userId, trackerId);
    return this.db.transaction(async (client) => {
      const rows = await client.query<ReportRow>(
        `update public.theft_reports set status = 'found', found_at = coalesce(found_at, now())
         where id = $1 returning *`,
        [reportId],
      );
      // Les voisins voient « retrouvé » pendant encore 24 h.
      await client.query(
        `update public.community_alerts set status = 'found',
           expires_at = now() + interval '24 hours'
         where report_id = $1`,
        [reportId],
      );
      return toDto(rows.rows[0]!);
    });
  }

  async createDocument(
    userId: string,
    reportId: string,
    baseUrl: string,
  ): Promise<{ url: string; expiresAt: string }> {
    const trackerId = await this.trackerOf(reportId);
    await this.trackers.assertOwner(userId, trackerId);
    const token = randomBytes(24).toString('base64url');
    const rows = await this.db.query<{ expires_at: Date }>(
      `insert into public.theft_documents (token_hash, report_id, created_by, expires_at)
       values ($1, $2, $3, now() + make_interval(days => ${DOCUMENT_DAYS}))
       returning expires_at`,
      [hash(token), reportId, userId],
    );
    return { url: `${baseUrl}/d/${token}`, expiresAt: rows[0]!.expires_at.toISOString() };
  }

  /** Le PDF d'un lien valide ; même 404 pour un lien inconnu ou expiré. */
  async document(token: string): Promise<Buffer> {
    if (!TOKEN.test(token)) throw new NotFoundException('Dossier introuvable ou expiré');
    const rows = await this.db.query<{
      report_id: string;
      tracker_id: string;
      name: string;
      type: string;
      identifier: string;
      head_count: number | null;
      species: string | null;
      herd_name: string | null;
      phone: string | null;
      status: 'stolen' | 'found';
      since: Date;
      reported_at: Date;
      found_at: Date | null;
      note: string | null;
    }>(
      `select r.id as report_id, r.tracker_id, t.name, t.type, t.identifier,
              h.head_count, h.species, h.name as herd_name, u.phone,
              r.status, r.since, r.reported_at, r.found_at, r.note
       from public.theft_documents d
       join public.theft_reports r on r.id = d.report_id
       join public.trackers t on t.id = r.tracker_id
       left join public.herds h on h.id = t.herd_id
       left join auth.users u on u.id = r.reported_by
       where d.token_hash = $1 and d.expires_at > now()`,
      [hash(token)],
    );
    const r = rows[0];
    if (!r) throw new NotFoundException('Dossier introuvable ou expiré');

    const end = r.found_at ?? new Date();
    const positions = await this.db.query<{ recorded_at: Date; lat: number; lng: number; speed_kmh: number }>(
      `select recorded_at, extensions.st_y(location::extensions.geometry) as lat,
              extensions.st_x(location::extensions.geometry) as lng, speed_kmh
       from public.positions
       where tracker_id = $1 and recorded_at between $2::timestamptz - interval '2 hours' and $3
       order by recorded_at limit 5000`,
      [r.tracker_id, r.since, end],
    );
    const alerts = await this.db.query<{ occurred_at: Date; kind: string }>(
      `select occurred_at, kind from public.alerts
       where tracker_id = $1 and occurred_at between $2::timestamptz - interval '6 hours' and $3
       order by occurred_at limit 100`,
      [r.tracker_id, r.since, end],
    );
    const data: TheftDocumentData = {
      reportId: r.report_id,
      trackerName: r.name,
      trackerLabel: TYPE_LABELS[r.type] ?? r.type,
      identifier: r.identifier,
      herd: r.head_count ? `${r.herd_name ?? ''}, ${r.head_count} ${r.species ?? 'têtes'}`.replace(/^, /, '') : null,
      ownerPhone: r.phone ? `+${r.phone.replace(/^\+/, '')}` : null,
      status: r.status,
      since: r.since,
      reportedAt: r.reported_at,
      foundAt: r.found_at,
      note: r.note,
      positions: positions.map((p) => ({
        recordedAt: p.recorded_at,
        lat: p.lat,
        lng: p.lng,
        speedKmh: p.speed_kmh,
      })),
      alerts: alerts.map((a) => ({ occurredAt: a.occurred_at, label: ALERT_LABELS[a.kind] ?? a.kind })),
      generatedAt: new Date(),
    };
    return renderTheftDocument(data);
  }

  // ---------------------------------------------------------- voisinage

  async getWatch(userId: string): Promise<WatchDto | null> {
    const rows = await this.db.query<WatchDto>(
      `select extensions.st_y(location::extensions.geometry) as lat,
              extensions.st_x(location::extensions.geometry) as lng, radius_km as "radiusKm"
       from public.community_watchers where user_id = $1`,
      [userId],
    );
    return rows[0] ?? null;
  }

  async setWatch(userId: string, input: WatchInputDto): Promise<WatchDto> {
    await this.db.query(
      `insert into public.community_watchers (user_id, location, radius_km)
       values ($1, private.blur(extensions.st_setsrid(extensions.st_makepoint($2::float8, $3::float8), 4326)::extensions.geography), $4)
       on conflict (user_id) do update set location = excluded.location, radius_km = excluded.radius_km`,
      [userId, input.lng, input.lat, input.radiusKm],
    );
    return (await this.getWatch(userId))!;
  }

  async stopWatch(userId: string): Promise<void> {
    await this.db.query('delete from public.community_watchers where user_id = $1', [userId]);
  }

  /** Vols signalés autour de l'éleveur inscrit, encore récents. */
  async communityAlerts(userId: string): Promise<CommunityAlertDto[]> {
    const rows = await this.db.query<{
      id: string;
      label: string;
      heading: string | null;
      status: 'stolen' | 'found';
      created_at: Date;
      lat: number;
      lng: number;
      distance_m: number;
      is_own: boolean;
    }>(
      `select a.id, a.label, a.heading, a.status, a.created_at,
              extensions.st_y(a.area::extensions.geometry) as lat,
              extensions.st_x(a.area::extensions.geometry) as lng,
              extensions.st_distance(a.area, w.location) as distance_m,
              r.reported_by = $1 as is_own
       from public.community_watchers w
       join public.community_alerts a
         on extensions.st_dwithin(a.area, w.location, w.radius_km * 1000)
       join public.theft_reports r on r.id = a.report_id
       where w.user_id = $1 and a.expires_at > now()
       order by a.created_at desc limit 50`,
      [userId],
    );
    return rows.map((r) => ({
      id: Number(r.id),
      label: r.label,
      heading: r.heading,
      status: r.status,
      createdAt: r.created_at.toISOString(),
      lat: r.lat,
      lng: r.lng,
      distanceKm: Math.round(r.distance_m / 100) / 10,
      isOwn: r.is_own,
    }));
  }

  private async trackerOf(reportId: string): Promise<string> {
    const rows = await this.db.query<{ tracker_id: string }>(
      'select tracker_id from public.theft_reports where id = $1',
      [reportId],
    );
    const trackerId = rows[0]?.tracker_id;
    if (!trackerId) throw new NotFoundException('Déclaration introuvable');
    return trackerId;
  }

  /** Juste avant la première alerte suspecte des 24 h, sinon il y a 6 h. */
  private async defaultSince(trackerId: string): Promise<Date> {
    const rows = await this.db.query<{ since: Date }>(
      `select coalesce(
         (select min(occurred_at) - interval '5 minutes' from public.alerts
          where tracker_id = $1 and kind::text = any($2)
            and occurred_at > now() - interval '24 hours'),
         now() - interval '6 hours') as since`,
      [trackerId, THEFT_SIGNS],
    );
    return rows[0]!.since;
  }
}
