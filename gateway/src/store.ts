import { Pool } from 'pg';
import { Protocol, DeviceFix } from './protocols/types';

export interface PositionStore {
  /** Identifiant Topp du boîtier, ou null s'il n'est enregistré par personne. */
  findTracker(protocol: Protocol, identifier: string): Promise<string | null>;
  /** Range les positions ; renvoie le nombre de nouvelles. */
  savePositions(trackerId: string, fixes: readonly DeviceFix[]): Promise<number>;
  /** Note que le boîtier s'est connecté, même sans position GPS. */
  markSeen(trackerId: string): Promise<void>;
  ping(): Promise<void>;
}

const CACHE_MS = 5 * 60_000;
const MISS_CACHE_MS = 60_000;
/** La date de connexion n'est écrite qu'au plus toutes les 5 minutes. */
const SEEN_EVERY_MS = 5 * 60_000;

/**
 * Accès à Postgres. La passerelle écrit directement dans public.positions
 * avec la source « device » : les déclencheurs existants (zones, nuit, vol,
 * troupeau, immobilité) produisent les alertes comme pour un téléphone.
 */
export class PgStore implements PositionStore {
  private readonly cache = new Map<string, { id: string | null; until: number }>();
  private readonly seen = new Map<string, number>();

  constructor(private readonly pool: Pool) {}

  async findTracker(protocol: Protocol, identifier: string): Promise<string | null> {
    const key = `${protocol}:${identifier}`;
    const cached = this.cache.get(key);
    if (cached && cached.until > Date.now()) return cached.id;
    // Les boîtiers ajoutent ou retirent parfois des zéros en tête
    // (IMEI en BCD, numéro JT/T 808 sur 12 chiffres).
    const { rows } = await this.pool.query<{ id: string }>(
      `select id from public.trackers
        where protocol = $1::public.link_protocol
          and ltrim(identifier, '0') = ltrim($2, '0')
        limit 1`,
      [protocol, identifier],
    );
    const id = rows[0]?.id ?? null;
    this.cache.set(key, { id, until: Date.now() + (id ? CACHE_MS : MISS_CACHE_MS) });
    if (this.cache.size > 10_000) this.cache.clear();
    return id;
  }

  async savePositions(trackerId: string, fixes: readonly DeviceFix[]): Promise<number> {
    if (fixes.length === 0) return 0;
    const result = await this.pool.query(
      `insert into public.positions
         (tracker_id, recorded_at, location, speed_kmh, heading, battery, source)
       select $1, p.recorded_at,
              extensions.st_setsrid(extensions.st_makepoint(p.lng, p.lat), 4326)::extensions.geography,
              p.speed_kmh, p.heading, p.battery, 'device'
       from unnest($2::timestamptz[], $3::float8[], $4::float8[], $5::real[], $6::real[], $7::smallint[])
         as p(recorded_at, lat, lng, speed_kmh, heading, battery)
       on conflict (tracker_id, recorded_at) do nothing`,
      [
        trackerId,
        fixes.map((f) => f.recordedAt),
        fixes.map((f) => f.lat),
        fixes.map((f) => f.lng),
        fixes.map((f) => f.speedKmh),
        fixes.map((f) => f.heading),
        fixes.map((f) => f.battery ?? null),
      ],
    );
    return result.rowCount ?? 0;
  }

  async markSeen(trackerId: string): Promise<void> {
    const now = Date.now();
    if ((this.seen.get(trackerId) ?? 0) > now - SEEN_EVERY_MS) return;
    this.seen.set(trackerId, now);
    if (this.seen.size > 50_000) this.seen.clear();
    // Ne touche pas last_positions : les déclencheurs d'alertes restent au repos.
    await this.pool.query('update public.trackers set device_seen_at = now() where id = $1', [trackerId]);
  }

  async ping(): Promise<void> {
    await this.pool.query('select 1');
  }
}
