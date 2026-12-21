import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { SignJWT } from 'jose';
import { generateKeyPairSync, randomUUID } from 'node:crypto';
import { Client } from 'pg';
import request from 'supertest';
import type { App } from 'supertest/types';
import { AppModule } from '../src/app.module';
import { PUSH_FETCH } from '../src/push/push.service';
import { configureApp } from '../src/setup';

const SECRET = 'secret-des-tests-de-bout-en-bout-topp-0123456789';
const SUPABASE_URL = 'http://127.0.0.1:54321';
const PUSH_SECRET = 'secret-de-la-base-pour-les-notifications-0123';

describe('Notifications', () => {
  let app: INestApplication<App>;
  let db: Client;
  const owner = randomUUID();
  const viewer = randomUUID();
  let trackerId: string;
  /** Faux Firebase : enregistre les messages, refuse un jeton « mort ». */
  const sent: { token: string; title: string; body: string; channel: string }[] = [];
  const fakeFetch = (url: string, init: RequestInit) => {
    if (url.startsWith('https://oauth2')) {
      return Promise.resolve(new Response(JSON.stringify({ access_token: 'ok' })));
    }
    const { message } = JSON.parse(init.body as string) as {
      message: { token: string; notification: { title: string; body: string }; android: { notification: { channel_id: string } } };
    };
    if (message.token.startsWith('mort')) return Promise.resolve(new Response('{}', { status: 404 }));
    sent.push({ token: message.token, ...message.notification, channel: message.android.notification.channel_id });
    return Promise.resolve(new Response('{}'));
  };

  const bearer = async (sub: string) =>
    `Bearer ${await new SignJWT({ sub })
      .setProtectedHeader({ alg: 'HS256' })
      .setIssuer(`${SUPABASE_URL}/auth/v1`)
      .setAudience('authenticated')
      .setExpirationTime('10m')
      .sign(new TextEncoder().encode(SECRET))}`;

  beforeAll(async () => {
    const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
    process.env.SUPABASE_URL = SUPABASE_URL;
    process.env.SUPABASE_JWT_SECRET = SECRET;
    process.env.PUSH_SECRET = PUSH_SECRET;
    process.env.FIREBASE_SERVICE_ACCOUNT = JSON.stringify({
      project_id: 'topp-test',
      client_email: 'push@topp-test.iam.gserviceaccount.com',
      private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }).toString(),
    });
    db = new Client({ connectionString: process.env.DATABASE_URL });
    await db.connect();
    await db.query('insert into auth.users (id, phone) values ($1, $2), ($3, $4)', [
      owner,
      `2217${(Date.now() + 41) % 1e8}`,
      viewer,
      `2217${(Date.now() + 42) % 1e8}`,
    ]);
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(PUSH_FETCH)
      .useValue(fakeFetch)
      .compile();
    app = moduleRef.createNestApplication();
    configureApp(app);
    await app.init();
    const res = await request(app.getHttpServer())
      .post('/trackers')
      .set('authorization', await bearer(owner))
      .send({ name: 'Vache Ndaga', type: 'cattle', protocol: 'phone' })
      .expect(201);
    trackerId = (res.body as { id: string }).id;
    await db.query(`insert into public.tracker_members (tracker_id, user_id, role) values ($1, $2, 'viewer')`, [
      trackerId,
      viewer,
    ]);
  });

  afterAll(async () => {
    delete process.env.PUSH_SECRET;
    delete process.env.FIREBASE_SERVICE_ACCOUNT;
    await db?.query('delete from auth.users where id = any($1)', [[owner, viewer]]);
    await db?.end();
    await app?.close();
  });

  const flush = (secret = PUSH_SECRET) =>
    request(app.getHttpServer()).post('/push/flush').set('x-push-secret', secret);

  it('enregistre les téléphones et refuse un jeton mal formé', async () => {
    const server = app.getHttpServer();
    await request(server).put('/me/devices').set('authorization', await bearer(owner))
      .send({ token: 'telephone-de-samba-0123456789', platform: 'android' }).expect(204);
    await request(server).put('/me/devices').set('authorization', await bearer(owner))
      .send({ token: 'mort-telephone-desinstalle-0123', platform: 'android' }).expect(204);
    await request(server).put('/me/devices').set('authorization', await bearer(viewer))
      .send({ token: 'telephone-du-voisin-0123456789', platform: 'ios' }).expect(204);
    await request(server).put('/me/devices').set('authorization', await bearer(owner))
      .send({ token: 'court', platform: 'android' }).expect(400);
    await request(server).put('/me/devices').send({ token: 'telephone-0123456789012', platform: 'android' }).expect(401);
  });

  it('protège le déclenchement par le secret de la base', async () => {
    await flush('mauvais-secret').expect(401);
    await request(app.getHttpServer()).post('/push/flush').expect(401);
  });

  it('prévient le propriétaire et l’abonné, une seule fois, et oublie le téléphone désinstallé', async () => {
    await db.query(
      `insert into public.alerts (tracker_id, kind, details) values ($1, 'night_movement', '{}'), ($1, 'left_zone', '{"zone_name":"Pâturage"}')`,
      [trackerId],
    );
    const first = await flush().expect(200);
    expect(first.body).toMatchObject({ alerts: 2, sent: 4, removedTokens: 1 });
    expect(sent).toEqual(
      expect.arrayContaining([
        { token: 'telephone-de-samba-0123456789', title: 'Urgent — Vache Ndaga', body: 'Vache Ndaga se déplace pendant la nuit.', channel: 'topp_urgent' },
        { token: 'telephone-du-voisin-0123456789', title: 'Vache Ndaga', body: 'Vache Ndaga est sorti de « Pâturage ».', channel: 'topp_alertes' },
      ]),
    );
    const second = await flush().expect(200);
    expect(second.body).toMatchObject({ alerts: 0, sent: 0 });
    const { rows } = await db.query<{ n: number }>(`select count(*)::int as n from public.push_devices where token like 'mort%'`);
    expect(rows[0]!.n).toBe(0);
  });

  it('n’envoie pas une alerte trop ancienne et se désinscrit à la déconnexion', async () => {
    await db.query(`insert into public.alerts (tracker_id, kind, occurred_at) values ($1, 'silent', now() - interval '3 hours')`, [trackerId]);
    const before = sent.length;
    expect((await flush().expect(200)).body).toMatchObject({ alerts: 0 });
    expect(sent.length).toBe(before);
    await request(app.getHttpServer())
      .delete('/me/devices/telephone-du-voisin-0123456789')
      .set('authorization', await bearer(viewer))
      .expect(204);
    const { rows } = await db.query<{ n: number }>('select count(*)::int as n from public.push_devices where user_id = $1', [viewer]);
    expect(rows[0]!.n).toBe(0);
  });
});
