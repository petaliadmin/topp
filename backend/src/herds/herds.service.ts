import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import type { PoolClient } from 'pg';
import { Database } from '../database/database.module';
import { HerdDto, HerdInputDto, MAX_HERDS } from './herds.dto';

interface HerdRow {
  id: string;
  owner_id: string;
  name: string;
  species: HerdDto['species'];
  head_count: number;
  isolation_m: number | null;
  tracker_ids: string[] | null;
  next_care: { label: string; dueOn: string } | null;
}

/** Colliers visibles par l'utilisateur, groupés par troupeau. */
const SELECT_HERDS = `
  select h.id, h.owner_id, h.name, h.species, h.head_count, h.isolation_m,
         array_remove(array_agg(t.id order by t.created_at), null) as tracker_ids,
         -- Prochain rappel : pour chaque soin, seule la dernière fois compte.
         (select json_build_object('label', c.label, 'dueOn', to_char(c.next_due, 'YYYY-MM-DD'))
          from (select distinct on (kind, lower(label)) label, next_due
                from public.herd_care where herd_id = h.id
                order by kind, lower(label), done_on desc, created_at desc) c
          where c.next_due is not null
          order by c.next_due limit 1) as next_care
  from public.herds h
  left join public.trackers t on t.herd_id = h.id
    and exists (select 1 from public.tracker_members m
                where m.tracker_id = t.id and m.user_id = $1)
  where h.owner_id = $1 or t.id is not null`;

const toDto = (row: HerdRow, userId: string): HerdDto => ({
  id: row.id,
  name: row.name,
  species: row.species,
  headCount: row.head_count,
  isolationM: row.isolation_m,
  isOwner: row.owner_id === userId,
  trackerIds: row.tracker_ids ?? [],
  nextCare: row.next_care,
});

@Injectable()
export class HerdsService {
  constructor(private readonly db: Database) {}

  async list(userId: string): Promise<HerdDto[]> {
    const rows = await this.db.query<HerdRow>(
      `${SELECT_HERDS} group by h.id order by h.created_at`,
      [userId],
    );
    return rows.map((r) => toDto(r, userId));
  }

  async create(userId: string, input: HerdInputDto): Promise<HerdDto> {
    const count = await this.db.query<{ n: number }>(
      'select count(*)::int as n from public.herds where owner_id = $1',
      [userId],
    );
    if ((count[0]?.n ?? 0) >= MAX_HERDS) {
      throw new ConflictException(`${MAX_HERDS} troupeaux au plus par compte.`);
    }
    const rows = await this.db.query<{ id: string }>(
      `insert into public.herds (owner_id, name, species, head_count, isolation_m)
       values ($1, $2, $3, $4, $5) returning id`,
      [userId, input.name.trim(), input.species, input.headCount, input.isolationM],
    );
    return this.get(userId, rows[0]!.id);
  }

  async update(userId: string, herdId: string, input: HerdInputDto): Promise<HerdDto> {
    await this.assertOwner(userId, herdId);
    await this.db.query(
      `update public.herds set name = $2, species = $3, head_count = $4, isolation_m = $5
       where id = $1`,
      [herdId, input.name.trim(), input.species, input.headCount, input.isolationM],
    );
    // Seuil changé : chaque collier repart d'un état calme.
    await this.db.query(
      'update public.trackers set isolation_streak = 0, isolation_alerted = false where herd_id = $1',
      [herdId],
    );
    return this.get(userId, herdId);
  }

  /** Les colliers restent ; ils ne font simplement plus partie d'un troupeau. */
  async remove(userId: string, herdId: string): Promise<void> {
    await this.assertOwner(userId, herdId);
    await this.db.query('delete from public.herds where id = $1', [herdId]);
  }

  /** Fixe la liste des colliers ; il faut être propriétaire de chacun. */
  async setCollars(userId: string, herdId: string, trackerIds: string[]): Promise<HerdDto> {
    await this.assertOwner(userId, herdId);
    const unique = [...new Set(trackerIds)];
    await this.db.transaction(async (client) => {
      const owned = await client.query<{ tracker_id: string }>(
        `select tracker_id from public.tracker_members
         where user_id = $1 and role = 'owner' and tracker_id = any($2::uuid[])`,
        [userId, unique],
      );
      if (owned.rowCount !== unique.length) {
        throw new ForbiddenException('Vous ne pouvez regrouper que vos propres colliers.');
      }
      await client.query(
        `update public.trackers set herd_id = null, isolation_streak = 0, isolation_alerted = false
         where herd_id = $1 and not (id = any($2::uuid[]))`,
        [herdId, unique],
      );
      await client.query(
        `update public.trackers set herd_id = $1, isolation_streak = 0, isolation_alerted = false
         where id = any($2::uuid[])`,
        [herdId, unique],
      );
    });
    return this.get(userId, herdId);
  }

  /**
   * Applique à tous les colliers du troupeau les réglages d'un seul : nuit,
   * protection contre le vol et zones dessinées (remplacées).
   */
  async copySettings(userId: string, herdId: string, fromTrackerId: string): Promise<{ updated: number }> {
    await this.assertOwner(userId, herdId);
    return this.db.transaction(async (client) => {
      const source = await client.query<{ id: string }>(
        'select id from public.trackers where id = $1 and herd_id = $2',
        [fromTrackerId, herdId],
      );
      if (source.rowCount === 0) {
        throw new BadRequestException('Ce collier ne fait pas partie du troupeau.');
      }
      const targets = await this.ownedCollars(client, userId, herdId, fromTrackerId);
      if (targets.length === 0) return { updated: 0 };

      await client.query(
        `update public.trackers t set
           night_from = s.night_from, night_until = s.night_until, night_move_m = s.night_move_m,
           night_anchor = null, night_of = null, night_streak = 0, night_alerted = false,
           speed_limit_kmh = s.speed_limit_kmh, speed_streak = 0, speed_alerted = false,
           silence_minutes = s.silence_minutes, silence_alerted = false,
           battery_min_pct = s.battery_min_pct, battery_alerted = false
         from public.trackers s
         where s.id = $1 and t.id = any($2::uuid[])`,
        [fromTrackerId, targets],
      );
      await client.query(
        'delete from public.geofences where tracker_id = any($1::uuid[]) and not is_primary',
        [targets],
      );
      await client.query(
        `insert into public.geofences
           (tracker_id, name, kind, area, center, radius_m, confirmations,
            active_from, active_until, notify_arrival, is_active)
         select target, g.name, g.kind, g.area, g.center, g.radius_m, g.confirmations,
                g.active_from, g.active_until, g.notify_arrival, g.is_active
         from public.geofences g, unnest($2::uuid[]) as target
         where g.tracker_id = $1 and not g.is_primary`,
        [fromTrackerId, targets],
      );
      return { updated: targets.length };
    });
  }

  private async ownedCollars(
    client: PoolClient,
    userId: string,
    herdId: string,
    except: string,
  ): Promise<string[]> {
    const rows = await client.query<{ id: string }>(
      `select t.id from public.trackers t
       join public.tracker_members m on m.tracker_id = t.id and m.user_id = $1 and m.role = 'owner'
       where t.herd_id = $2 and t.id <> $3`,
      [userId, herdId, except],
    );
    return rows.rows.map((r) => r.id);
  }

  private async get(userId: string, herdId: string): Promise<HerdDto> {
    const rows = await this.db.query<HerdRow>(
      `${SELECT_HERDS} and h.id = $2 group by h.id`,
      [userId, herdId],
    );
    if (!rows[0]) throw new NotFoundException('Troupeau introuvable');
    return toDto(rows[0], userId);
  }

  private async assertOwner(userId: string, herdId: string): Promise<void> {
    const rows = await this.db.query<{ owner_id: string }>(
      'select owner_id from public.herds where id = $1',
      [herdId],
    );
    const owner = rows[0]?.owner_id;
    if (!owner) throw new NotFoundException('Troupeau introuvable');
    if (owner !== userId) {
      throw new ForbiddenException('Seul le propriétaire peut modifier ce troupeau.');
    }
  }
}
