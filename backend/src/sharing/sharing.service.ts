import { ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { createHash, randomBytes } from 'node:crypto';
import { Database } from '../database/database.module';
import { TrackersService } from '../trackers/trackers.service';
import { ShareLinkDto, SharedPositionDto } from './sharing.dto';

/** Au-delà, on demande de révoquer d'anciens liens. */
export const MAX_ACTIVE_LINKS = 10;
const TOKEN = /^[A-Za-z0-9_-]{32}$/;

/** Seule l'empreinte du jeton est gardée : une fuite de la base ne donne aucun lien. */
export function hashToken(token: string): Buffer {
  return createHash('sha256').update(token).digest();
}

@Injectable()
export class SharingService {
  constructor(
    private readonly db: Database,
    private readonly trackers: TrackersService,
  ) {}

  async create(
    userId: string,
    trackerId: string,
    durationMinutes: number,
  ): Promise<ShareLinkDto & { token: string }> {
    await this.trackers.assertOwner(userId, trackerId);
    const active = await this.list(userId, trackerId);
    if (active.length >= MAX_ACTIVE_LINKS) {
      throw new ConflictException(
        `Déjà ${MAX_ACTIVE_LINKS} liens actifs : révoquez-en un avant d’en créer un autre.`,
      );
    }
    const token = randomBytes(24).toString('base64url');
    const rows = await this.db.query<{ id: string; expires_at: Date }>(
      `insert into public.share_links (tracker_id, token_hash, created_by, expires_at)
       values ($1, $2, $3, now() + make_interval(mins => $4))
       returning id, expires_at`,
      [trackerId, hashToken(token), userId, durationMinutes],
    );
    const row = rows[0]!;
    return { id: row.id, expiresAt: row.expires_at.toISOString(), token };
  }

  async list(userId: string, trackerId: string): Promise<ShareLinkDto[]> {
    await this.trackers.assertOwner(userId, trackerId);
    const rows = await this.db.query<{ id: string; expires_at: Date }>(
      `select id, expires_at from public.share_links
       where tracker_id = $1 and revoked_at is null and expires_at > now()
       order by expires_at`,
      [trackerId],
    );
    return rows.map((r) => ({ id: r.id, expiresAt: r.expires_at.toISOString() }));
  }

  async revoke(userId: string, linkId: string): Promise<void> {
    const rows = await this.db.query<{ tracker_id: string }>(
      'select tracker_id from public.share_links where id = $1',
      [linkId],
    );
    const trackerId = rows[0]?.tracker_id;
    if (!trackerId) throw new NotFoundException('Lien introuvable');
    await this.trackers.assertOwner(userId, trackerId);
    await this.db.query(
      'update public.share_links set revoked_at = coalesce(revoked_at, now()) where id = $1',
      [linkId],
    );
  }

  /**
   * Position vue par le destinataire du lien. Un jeton inconnu, expiré ou
   * révoqué donne la même réponse, pour ne rien révéler.
   */
  async resolve(token: string): Promise<SharedPositionDto> {
    if (!TOKEN.test(token)) throw new NotFoundException('Lien expiré ou inconnu');
    const rows = await this.db.query<{
      name: string;
      type: string;
      expires_at: Date;
      recorded_at: Date | null;
      lat: number | null;
      lng: number | null;
      speed_kmh: number | null;
    }>(
      `select t.name, t.type, s.expires_at, lp.recorded_at, lp.speed_kmh,
              extensions.st_y(lp.location::extensions.geometry) as lat,
              extensions.st_x(lp.location::extensions.geometry) as lng
       from public.share_links s
       join public.trackers t on t.id = s.tracker_id
       left join public.last_positions lp on lp.tracker_id = t.id
       where s.token_hash = $1 and s.revoked_at is null and s.expires_at > now()`,
      [hashToken(token)],
    );
    const row = rows[0];
    if (!row) throw new NotFoundException('Lien expiré ou inconnu');
    return {
      name: row.name,
      type: row.type,
      expiresAt: row.expires_at.toISOString(),
      position:
        row.recorded_at && row.lat !== null && row.lng !== null
          ? {
              lat: row.lat,
              lng: row.lng,
              recordedAt: row.recorded_at.toISOString(),
              speedKmh: row.speed_kmh ?? 0,
            }
          : null,
    };
  }
}
