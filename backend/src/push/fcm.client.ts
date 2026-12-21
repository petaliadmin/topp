import { createSign } from 'node:crypto';
import { FirebaseAccount } from '../config/env';

export type Fetch = typeof fetch;

export interface FcmMessage {
  token: string;
  title: string;
  body: string;
  data: Record<string, string>;
  channelId: string;
  urgent: boolean;
  /** Une notification remplace la précédente du même tag. */
  tag: string;
}

/** Résultat d'un envoi : le jeton est-il encore valable ? */
export type FcmResult = 'sent' | 'invalid_token' | 'retry';

const TOKEN_URL = 'https://oauth2.googleapis.com/token';
const SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

const base64url = (data: string | Buffer) => Buffer.from(data).toString('base64url');

/**
 * Client minimal de Firebase Cloud Messaging (API HTTP v1). Le jeton d'accès
 * OAuth est obtenu avec le compte de service (JWT RS256) et gardé 50 minutes.
 */
export class FcmClient {
  private accessToken: { value: string; until: number } | null = null;

  constructor(
    private readonly account: FirebaseAccount,
    private readonly fetchFn: Fetch = fetch,
    private readonly now: () => number = Date.now,
  ) {}

  async send(message: FcmMessage): Promise<FcmResult> {
    const response = await this.fetchFn(
      `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(this.account.projectId)}/messages:send`,
      {
        method: 'POST',
        headers: {
          authorization: `Bearer ${await this.token()}`,
          'content-type': 'application/json',
        },
        body: JSON.stringify({ message: toPayload(message) }),
        signal: AbortSignal.timeout(10_000),
      },
    );
    if (response.ok) return 'sent';
    const text = await response.text();
    // Jeton désinstallé ou mal formé : le téléphone ne recevra plus rien.
    if (response.status === 404 || (response.status === 400 && /registration token/i.test(text))) {
      return 'invalid_token';
    }
    if (response.status === 401) this.accessToken = null;
    return 'retry';
  }

  private async token(): Promise<string> {
    const now = this.now();
    if (this.accessToken && this.accessToken.until > now) return this.accessToken.value;
    const issuedAt = Math.floor(now / 1000);
    const unsigned = `${base64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))}.${base64url(
      JSON.stringify({
        iss: this.account.clientEmail,
        scope: SCOPE,
        aud: TOKEN_URL,
        iat: issuedAt,
        exp: issuedAt + 3600,
      }),
    )}`;
    const signature = createSign('RSA-SHA256').update(unsigned).sign(this.account.privateKey);
    const response = await this.fetchFn(TOKEN_URL, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
        assertion: `${unsigned}.${base64url(signature)}`,
      }).toString(),
      signal: AbortSignal.timeout(10_000),
    });
    if (!response.ok) throw new Error(`Firebase refuse le compte de service (${response.status})`);
    const { access_token: value } = (await response.json()) as { access_token: string };
    this.accessToken = { value, until: now + 50 * 60_000 };
    return value;
  }
}

export function toPayload(message: FcmMessage) {
  return {
    token: message.token,
    notification: { title: message.title, body: message.body },
    data: message.data,
    android: {
      priority: message.urgent ? 'HIGH' : 'NORMAL',
      // Une alerte de plus d'une heure n'a plus d'intérêt.
      ttl: '3600s',
      notification: {
        channel_id: message.channelId,
        tag: message.tag,
        sound: 'default',
        default_vibrate_timings: true,
      },
    },
    apns: {
      headers: { 'apns-priority': message.urgent ? '10' : '5' },
      payload: { aps: { sound: 'default', 'thread-id': message.tag } },
    },
  };
}
