import { BadRequestException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { Database } from '../database/database.module';
import { TrackersService } from '../trackers/trackers.service';
import {
  CareDto,
  CareInputDto,
  NearbyQueryDto,
  WaterPointDto,
  WaterPointInputDto,
} from './health-care.dto';

interface CareRow {
  id: string;
  herd_id: string;
  kind: CareDto['kind'];
  label: string;
  done_on: string;
  next_due: string | null;
  heads: number | null;
  note: string | null;
}

const toCare = (r: CareRow): CareDto => ({
  id: r.id,
  herdId: r.herd_id,
  kind: r.kind,
  label: r.label,
  doneOn: r.done_on,
  nextDue: r.next_due,
  heads: r.heads,
  note: r.note,
});

const CARE_COLUMNS = `id, herd_id, kind, label, to_char(done_on, 'YYYY-MM-DD') as done_on,
  to_char(next_due, 'YYYY-MM-DD') as next_due, heads, note`;

/** Points d'eau gardés par compte. */
const MAX_WATER_POINTS = 200;

@Injectable()
export class HealthCareService {
  constructor(
    private readonly db: Database,
    private readonly trackers: TrackersService,
  ) {}

  async setHealthWatch(userId: string, trackerId: string, stillMinutes: number | null): Promise<void> {
    await this.trackers.assertOwner(userId, trackerId);
    await this.db.query(
      `update public.trackers set still_minutes = $2, still_anchor = null,
         still_since = null, still_alerted = false
       where id = $1`,
      [trackerId, stillMinutes],
    );
  }

  // -------------------------------------------------------------- carnet

  async care(userId: string, herdId: string): Promise<CareDto[]> {
    await this.assertCanRead(userId, herdId);
    const rows = await this.db.query<CareRow>(
      `select ${CARE_COLUMNS} from public.herd_care where herd_id = $1
       order by done_on desc, created_at desc limit 200`,
      [herdId],
    );
    return rows.map(toCare);
  }

  async addCare(userId: string, herdId: string, input: CareInputDto): Promise<CareDto> {
    await this.assertHerdOwner(userId, herdId);
    const doneOn = input.doneOn.slice(0, 10);
    const nextDue = input.nextDue?.slice(0, 10) ?? null;
    if (nextDue !== null && nextDue <= doneOn) {
      throw new BadRequestException('Le rappel doit venir après la date du soin.');
    }
    const rows = await this.db.query<CareRow>(
      `insert into public.herd_care (herd_id, kind, label, done_on, next_due, heads, note, created_by)
       values ($1, $2, $3, $4::date, $5::date, $6, nullif(trim($7), ''), $8)
       returning ${CARE_COLUMNS}`,
      [
        herdId,
        input.kind,
        input.label.trim(),
        doneOn,
        nextDue,
        input.heads ?? null,
        input.note ?? null,
        userId,
      ],
    );
    return toCare(rows[0]!);
  }

  async removeCare(userId: string, careId: string): Promise<void> {
    const rows = await this.db.query<{ herd_id: string }>(
      'select herd_id from public.herd_care where id = $1',
      [careId],
    );
    const herdId = rows[0]?.herd_id;
    if (!herdId) throw new NotFoundException('Soin introuvable');
    await this.assertHerdOwner(userId, herdId);
    await this.db.query('delete from public.herd_care where id = $1', [careId]);
  }

  // --------------------------------------------------------- points d'eau

  async waterPoints(userId: string, near: NearbyQueryDto): Promise<WaterPointDto[]> {
    const rows = await this.db.query<{
      id: string;
      kind: string;
      name: string;
      lat: number;
      lng: number;
      shared: boolean;
      status: string;
      status_at: Date;
      distance_m: number;
      is_own: boolean;
    }>(
      `with here as (
         select extensions.st_setsrid(extensions.st_makepoint($2::float8, $3::float8), 4326)::extensions.geography as p
       )
       select w.id, w.kind, w.name, w.shared, w.status, w.status_at,
              extensions.st_y(w.location::extensions.geometry) as lat,
              extensions.st_x(w.location::extensions.geometry) as lng,
              extensions.st_distance(w.location, here.p) as distance_m,
              w.created_by = $1 as is_own
       from public.water_points w, here
       where (w.shared or w.created_by = $1)
         and extensions.st_dwithin(w.location, here.p, $4 * 1000)
       order by distance_m limit 100`,
      [userId, near.lng, near.lat, near.radiusKm ?? 30],
    );
    return rows.map((r) => ({
      id: r.id,
      kind: r.kind,
      name: r.name,
      lat: r.lat,
      lng: r.lng,
      shared: r.shared,
      status: r.status,
      statusAt: r.status_at.toISOString(),
      distanceKm: Math.round(r.distance_m / 100) / 10,
      isOwn: r.is_own,
    }));
  }

  async addWaterPoint(userId: string, input: WaterPointInputDto): Promise<{ id: string }> {
    const count = await this.db.query<{ n: number }>(
      'select count(*)::int as n from public.water_points where created_by = $1',
      [userId],
    );
    if ((count[0]?.n ?? 0) >= MAX_WATER_POINTS) {
      throw new ForbiddenException(`${MAX_WATER_POINTS} points d’eau au plus par compte.`);
    }
    const rows = await this.db.query<{ id: string }>(
      `insert into public.water_points (created_by, kind, name, location, shared)
       values ($1, $2, $3,
               extensions.st_setsrid(extensions.st_makepoint($4::float8, $5::float8), 4326)::extensions.geography,
               $6)
       returning id`,
      [userId, input.kind, input.name.trim(), input.lng, input.lat, input.shared],
    );
    return { id: rows[0]!.id };
  }

  /**
   * L'état d'un point partagé (à sec, en panne) peut être signalé par tout
   * éleveur qui le voit : c'est l'information la plus utile à tous.
   */
  async setWaterStatus(userId: string, pointId: string, status: string): Promise<void> {
    const rows = await this.db.query<{ id: string }>(
      `update public.water_points set status = $3, status_at = now()
       where id = $1 and (shared or created_by = $2) returning id`,
      [pointId, userId, status],
    );
    if (rows.length === 0) throw new NotFoundException('Point d’eau introuvable');
  }

  async removeWaterPoint(userId: string, pointId: string): Promise<void> {
    const rows = await this.db.query<{ created_by: string; shared: boolean }>(
      'select created_by, shared from public.water_points where id = $1',
      [pointId],
    );
    const point = rows[0];
    if (!point || (point.created_by !== userId && !point.shared)) {
      throw new NotFoundException('Point d’eau introuvable');
    }
    if (point.created_by !== userId) {
      throw new ForbiddenException('Seul celui qui l’a ajouté peut le supprimer.');
    }
    await this.db.query('delete from public.water_points where id = $1', [pointId]);
  }

  private async assertHerdOwner(userId: string, herdId: string): Promise<void> {
    const rows = await this.db.query<{ owner_id: string }>(
      'select owner_id from public.herds where id = $1',
      [herdId],
    );
    const owner = rows[0]?.owner_id;
    if (!owner) throw new NotFoundException('Troupeau introuvable');
    if (owner !== userId) throw new ForbiddenException('Seul le propriétaire tient le carnet.');
  }

  private async assertCanRead(userId: string, herdId: string): Promise<void> {
    const rows = await this.db.query<{ ok: boolean }>(
      `select exists (
         select 1 from public.herds h
         where h.id = $1 and (h.owner_id = $2 or exists (
           select 1 from public.trackers t
           join public.tracker_members m on m.tracker_id = t.id and m.user_id = $2
           where t.herd_id = h.id))
       ) as ok`,
      [herdId, userId],
    );
    if (!rows[0]?.ok) throw new NotFoundException('Troupeau introuvable');
  }
}
