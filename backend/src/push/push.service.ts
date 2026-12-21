import { Inject, Injectable, Logger } from '@nestjs/common';
import { ENV, Env } from '../config/env';
import { Database } from '../database/database.module';
import { FcmClient, FcmResult, Fetch } from './fcm.client';
import { FlushResultDto } from './push.dto';
import { CHANNEL, SEVERITY, pushText } from './push-text';

export const PUSH_FETCH = Symbol('PUSH_FETCH');

/** Une alerte plus vieille n'est plus envoyée : elle reste dans l'app. */
const MAX_AGE = '2 hours';
const MAX_ATTEMPTS = 5;
const BATCH = 200;

interface PendingAlert {
  id: string;
  tracker_id: string;
  kind: string;
  details: Record<string, unknown>;
  name: string;
}

@Injectable()
export class PushService {
  private readonly logger = new Logger(PushService.name);
  private readonly fcm: FcmClient | null;

  constructor(
    private readonly db: Database,
    @Inject(ENV) env: Env,
    @Inject(PUSH_FETCH) fetchFn: Fetch,
  ) {
    this.fcm = env.firebase ? new FcmClient(env.firebase, fetchFn) : null;
  }

  async register(userId: string, token: string, platform: 'android' | 'ios'): Promise<void> {
    // Un téléphone passé à un autre compte change de propriétaire.
    await this.db.query(
      `insert into public.push_devices (token, user_id, platform) values ($1, $2, $3)
       on conflict (token) do update
         set user_id = excluded.user_id, platform = excluded.platform, updated_at = now()`,
      [token, userId, platform],
    );
    // Au plus 10 téléphones par compte : les plus anciens sortent.
    await this.db.query(
      `delete from public.push_devices where user_id = $1 and token not in (
         select token from public.push_devices where user_id = $1 order by updated_at desc limit 10)`,
      [userId],
    );
  }

  async unregister(userId: string, token: string): Promise<void> {
    await this.db.query('delete from public.push_devices where token = $1 and user_id = $2', [token, userId]);
  }

  /** Envoie les alertes en attente ; appelée par la base à chaque nouvelle alerte. */
  async flush(): Promise<FlushResultDto> {
    const result: FlushResultDto = { alerts: 0, sent: 0, removedTokens: 0 };
    if (!this.fcm) return result;
    await this.db.query(
      `update public.alerts set pushed_at = now()
        where pushed_at is null and (occurred_at < now() - interval '${MAX_AGE}' or push_attempts >= ${MAX_ATTEMPTS})`,
    );
    // Réservation : deux appels simultanés ne prennent pas les mêmes alertes.
    const alerts = await this.db.query<PendingAlert>(
      `with picked as (
         select id from public.alerts
          where pushed_at is null
            and (push_claimed_at is null or push_claimed_at < now() - interval '2 minutes')
          order by id
          limit ${BATCH}
          for update skip locked)
       update public.alerts a
          set push_claimed_at = now(), push_attempts = a.push_attempts + 1
         from picked, public.trackers t
        where a.id = picked.id and t.id = a.tracker_id
       returning a.id::text, a.tracker_id, a.kind::text, a.details, t.name`,
    );
    result.alerts = alerts.length;
    if (alerts.length === 0) return result;

    const devices = await this.db.query<{ tracker_id: string; token: string }>(
      `select distinct m.tracker_id, d.token
         from public.tracker_members m
         join public.push_devices d on d.user_id = m.user_id
        where m.tracker_id = any($1::uuid[])`,
      [[...new Set(alerts.map((a) => a.tracker_id))]],
    );
    const invalid = new Set<string>();
    const delivered: string[] = [];
    for (const alert of alerts) {
      const tokens = devices.filter((d) => d.tracker_id === alert.tracker_id && !invalid.has(d.token));
      const severity = SEVERITY[alert.kind] ?? 'warning';
      const { title, body } = pushText(alert.kind, alert.name, alert.details);
      const outcomes = await Promise.all(
        tokens.map(({ token }) =>
          this.fcm!.send({
            token,
            title,
            body,
            data: { alertId: alert.id, trackerId: alert.tracker_id, kind: alert.kind },
            channelId: CHANNEL[severity],
            urgent: severity !== 'info',
            tag: `${alert.tracker_id}:${alert.kind}`,
          }).then(
            (outcome): [string, FcmResult] => [token, outcome],
            (error: unknown): [string, FcmResult] => {
              this.logger.warn(`Envoi Firebase impossible : ${error instanceof Error ? error.message : String(error)}`);
              return [token, 'retry'];
            },
          ),
        ),
      );
      for (const [token, outcome] of outcomes) {
        if (outcome === 'sent') result.sent++;
        if (outcome === 'invalid_token') invalid.add(token);
      }
      // Réessayée plus tard seulement si un envoi a échoué pour une raison passagère.
      if (!outcomes.some(([, outcome]) => outcome === 'retry')) delivered.push(alert.id);
    }
    if (delivered.length > 0) {
      await this.db.query('update public.alerts set pushed_at = now() where id = any($1::bigint[])', [delivered]);
    }
    if (invalid.size > 0) {
      await this.db.query('delete from public.push_devices where token = any($1)', [[...invalid]]);
      result.removedTokens = invalid.size;
    }
    return result;
  }
}
