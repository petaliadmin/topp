import { createVerify, generateKeyPairSync } from 'node:crypto';
import { FcmClient, Fetch, toPayload } from './fcm.client';
import { pushText } from './push-text';
import { loadEnv } from '../config/env';

const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const account = {
  projectId: 'topp-test',
  clientEmail: 'push@topp-test.iam.gserviceaccount.com',
  privateKey: privateKey.export({ type: 'pkcs8', format: 'pem' }).toString(),
};

function fakeFirebase(sendStatus: number, sendBody = '{}') {
  const calls: { url: string; body: string; auth?: string }[] = [];
  const fetchFn = ((url: string, init: RequestInit) => {
    const body = init.body as string;
    calls.push({ url, body, auth: (init.headers as Record<string, string>).authorization });
    if (url.startsWith('https://oauth2')) {
      return Promise.resolve(new Response(JSON.stringify({ access_token: 'jeton-oauth' })));
    }
    return Promise.resolve(new Response(sendBody, { status: sendStatus }));
  }) as unknown as Fetch;
  return { calls, fetchFn };
}

const message = {
  token: 'jeton-du-telephone-0123456789',
  title: 'Urgent — Vache Ndaga',
  body: 'Vache Ndaga se déplace pendant la nuit.',
  data: { alertId: '1' },
  channelId: 'topp_urgent',
  urgent: true,
  tag: 't:night_movement',
};

describe('FcmClient', () => {
  it('signe le JWT du compte de service et garde le jeton OAuth', async () => {
    const { calls, fetchFn } = fakeFirebase(200);
    const client = new FcmClient(account, fetchFn, () => 1_800_000_000_000);
    expect(await client.send(message)).toBe('sent');
    expect(await client.send(message)).toBe('sent');
    const oauth = calls.filter((c) => c.url.startsWith('https://oauth2'));
    expect(oauth).toHaveLength(1);
    const assertion = new URLSearchParams(oauth[0]!.body).get('assertion')!;
    const [head, claims, signature] = assertion.split('.');
    const valid = createVerify('RSA-SHA256').update(`${head}.${claims}`).verify(publicKey, Buffer.from(signature!, 'base64url'));
    expect(valid).toBe(true);
    expect(JSON.parse(Buffer.from(claims!, 'base64url').toString())).toMatchObject({
      iss: account.clientEmail,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
    });
    expect(calls[1]).toMatchObject({
      url: 'https://fcm.googleapis.com/v1/projects/topp-test/messages:send',
      auth: 'Bearer jeton-oauth',
    });
  });

  it('reconnaît un téléphone désinstallé et une panne passagère', async () => {
    expect(await new FcmClient(account, fakeFirebase(404).fetchFn).send(message)).toBe('invalid_token');
    expect(
      await new FcmClient(account, fakeFirebase(400, '{"error":{"message":"The registration token is not a valid FCM registration token"}}').fetchFn).send(message),
    ).toBe('invalid_token');
    expect(await new FcmClient(account, fakeFirebase(503).fetchFn).send(message)).toBe('retry');
  });

  it('envoie les alertes urgentes en priorité haute sur leur canal', () => {
    expect(toPayload(message).android).toMatchObject({ priority: 'HIGH', notification: { channel_id: 'topp_urgent' } });
    expect(toPayload({ ...message, urgent: false }).android.priority).toBe('NORMAL');
  });
});

describe('Textes et configuration', () => {
  it('nomme la zone quittée et marque l’urgence', () => {
    expect(pushText('left_zone', 'Vache Ndaga', { zone_name: 'Pâturage' })).toEqual({
      title: 'Vache Ndaga',
      body: 'Vache Ndaga est sorti de « Pâturage ».',
    });
    expect(pushText('sos', 'Awa', {}).title).toBe('Urgent — Awa');
  });

  it('lit le compte de service en JSON ou en base64 et refuse le reste', () => {
    const base = { DATABASE_URL: 'postgresql://localhost/topp', SUPABASE_URL: 'https://abcd.supabase.co' };
    const json = JSON.stringify({ project_id: 'p', client_email: 'e', private_key: account.privateKey });
    expect(loadEnv({ ...base, FIREBASE_SERVICE_ACCOUNT: json }).firebase?.projectId).toBe('p');
    expect(loadEnv({ ...base, FIREBASE_SERVICE_ACCOUNT: Buffer.from(json).toString('base64') }).firebase?.projectId).toBe('p');
    expect(() => loadEnv({ ...base, FIREBASE_SERVICE_ACCOUNT: '{"project_id":"p"}' })).toThrow(/FIREBASE_SERVICE_ACCOUNT/);
    expect(() => loadEnv({ ...base, PUSH_SECRET: 'court' })).toThrow(/PUSH_SECRET/);
  });
});
