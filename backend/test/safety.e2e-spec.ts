import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { SignJWT } from 'jose';
import { randomUUID } from 'node:crypto';
import { Client } from 'pg';
import request from 'supertest';
import type { App } from 'supertest/types';
import { AppModule } from '../src/app.module';
import { SafetyService } from '../src/safety/safety.service';
import { configureApp } from '../src/setup';

const SECRET = 'secret-des-tests-de-bout-en-bout-topp-0123456789';
const SUPABASE_URL = 'http://127.0.0.1:54321';

describe('Zones, alertes et partage', () => {
  let app: INestApplication<App>;
  let db: Client;
  const owner = randomUUID();
  const viewer = randomUUID();
  const stranger = randomUUID();
  let boatId: string;

  const token = (sub: string) =>
    new SignJWT({ sub })
      .setProtectedHeader({ alg: 'HS256' })
      .setIssuer(`${SUPABASE_URL}/auth/v1`)
      .setAudience('authenticated')
      .setExpirationTime('10m')
      .sign(new TextEncoder().encode(SECRET));

  const as = async (user: string) => {
    const bearer = `Bearer ${await token(user)}`;
    const http = request(app.getHttpServer());
    return {
      get: (url: string) => http.get(url).set('Authorization', bearer),
      put: (url: string, body: Record<string, unknown>) =>
        http.put(url).set('Authorization', bearer).send(body),
      post: (url: string, body: Record<string, unknown> = {}) =>
        http.post(url).set('Authorization', bearer).send(body),
      delete: (url: string) => http.delete(url).set('Authorization', bearer),
    };
  };
  const anonymous = () => request(app.getHttpServer());
  const at = (minutesAgo: number) => new Date(Date.now() - minutesAgo * 60_000).toISOString();
  type Alert = { kind: string; trackerId: string };

  beforeAll(async () => {
    process.env.SUPABASE_URL = SUPABASE_URL;
    process.env.SUPABASE_JWT_SECRET = SECRET;
    process.env.PUBLIC_URL = 'https://topp.example';
    db = new Client({ connectionString: process.env.DATABASE_URL });
    await db.connect();
    const phone = (n: number) => `2217${(Date.now() + n) % 1e8}`;
    await db.query('insert into auth.users (id, phone) values ($1, $2), ($3, $4), ($5, $6)', [
      owner, phone(10), viewer, phone(11), stranger, phone(12),
    ]);
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    configureApp(app);
    await app.init();

    const res = await (await as(owner))
      .post('/trackers', { name: 'Pirogue Yaay Fatou', type: 'boat', protocol: 'phone' })
      .expect(201);
    boatId = (res.body as { id: string }).id;
    await db.query(
      `insert into public.tracker_members (tracker_id, user_id, role) values ($1, $2, 'viewer')`,
      [boatId, viewer],
    );
  });

  afterAll(async () => {
    await db?.query('delete from auth.users where id = any($1)', [[owner, viewer, stranger]]);
    await db?.end();
    await app?.close();
  });

  it('une sortie de zone crée une alerte, visible par les membres', async () => {
    const o = await as(owner);
    await o
      .post(`/trackers/${boatId}/positions`, {
        positions: [{ recordedAt: at(10), lat: 14.918, lng: -17.12 }],
      })
      .expect(200);
    const zone = await o
      .put(`/trackers/${boatId}/geofence`, { lat: 14.918, lng: -17.12, radiusM: 1000 })
      .expect(200);
    expect(zone.body).toMatchObject({ radiusM: 1000, isOutside: false });

    await o
      .post(`/trackers/${boatId}/positions`, {
        positions: [
          { recordedAt: at(8), lat: 14.95, lng: -17.2 },
          { recordedAt: at(6), lat: 14.96, lng: -17.3 },
        ],
      })
      .expect(200);

    for (const user of [owner, viewer]) {
      const alerts = (await (await as(user)).get('/alerts').expect(200)).body as Alert[];
      expect(alerts.filter((a) => a.kind === 'left_zone')).toHaveLength(1);
    }
    const stranger_ = (await (await as(stranger)).get('/alerts').expect(200)).body as Alert[];
    expect(stranger_).toEqual([]);

    const list = (await o.get('/trackers').expect(200)).body as {
      geofence: { isOutside: boolean };
    }[];
    expect(list[0]!.geofence.isOutside).toBe(true);
  });

  it('seul le propriétaire place une zone ou une heure de retour', async () => {
    const v = await as(viewer);
    await v.put(`/trackers/${boatId}/geofence`, { lat: 14, lng: -17, radiusM: 500 }).expect(403);
    await v.put(`/trackers/${boatId}/return`, { returnBy: at(-60) }).expect(403);
    await (await as(stranger))
      .put(`/trackers/${boatId}/geofence`, { lat: 14, lng: -17, radiusM: 500 })
      .expect(404);
    await (await as(owner))
      .put(`/trackers/${boatId}/geofence`, { lat: 14, lng: -17, radiusM: 10 })
      .expect(400);
  });

  it('signale une pirogue non rentrée à l’heure, une seule fois', async () => {
    const o = await as(owner);
    await o.put(`/trackers/${boatId}/return`, { returnBy: at(60 * 24 * 8 * -1) }).expect(400);
    await o.put(`/trackers/${boatId}/return`, { returnBy: at(1) }).expect(400);
    await o.put(`/trackers/${boatId}/return`, { returnBy: at(-30) }).expect(204);
    // L'heure passe : on la recule directement dans la base.
    await db.query(`update public.trackers set return_by = now() - interval '1 minute' where id = $1`, [
      boatId,
    ]);
    const safety = app.get(SafetyService);
    await safety.checkReturns();
    await safety.checkReturns();
    const alerts = (await o.get('/alerts').expect(200)).body as Alert[];
    expect(alerts.filter((a) => a.kind === 'not_returned')).toHaveLength(1);
    await o.put(`/trackers/${boatId}/return`, { returnBy: null }).expect(204);
  });

  it('un SOS est vu par tous les membres', async () => {
    await (await as(viewer)).post(`/trackers/${boatId}/sos`).expect(201);
    const alerts = (await (await as(owner)).get('/alerts?limit=1').expect(200)).body as Alert[];
    expect(alerts).toEqual([expect.objectContaining({ kind: 'sos', trackerId: boatId })]);
    await (await as(stranger)).post(`/trackers/${boatId}/sos`).expect(404);
  });

  it('un lien de suivi montre la position puis s’arrête quand on le révoque', async () => {
    const o = await as(owner);
    await (await as(viewer))
      .post(`/trackers/${boatId}/share-links`, { durationMinutes: 60 })
      .expect(403);
    await o.post(`/trackers/${boatId}/share-links`, { durationMinutes: 5 }).expect(400);

    const created = (
      await o.post(`/trackers/${boatId}/share-links`, { durationMinutes: 60 }).expect(201)
    ).body as { id: string; url: string };
    expect(created.url).toMatch(/^https:\/\/topp\.example\/s\/[A-Za-z0-9_-]{32}$/);
    const path = new URL(created.url).pathname;

    const page = await anonymous().get(path).expect(200);
    expect(page.headers['content-type']).toMatch(/html/);
    expect(page.headers['content-security-policy']).toMatch(/script-src 'nonce-/);
    expect(page.text).not.toContain('Yaay Fatou');

    const data = await anonymous().get(`${path}/data`).expect(200);
    expect(data.body).toMatchObject({ name: 'Pirogue Yaay Fatou', type: 'boat' });
    expect((data.body as { position: { lat: number } }).position.lat).toBeCloseTo(14.96, 6);

    // La base ne garde que l'empreinte du jeton.
    const stored = await db.query('select token_hash from public.share_links where id = $1', [
      created.id,
    ]);
    expect((stored.rows[0] as { token_hash: Buffer }).token_hash.toString('utf8')).not.toContain(
      path.split('/').pop(),
    );

    expect((await o.get(`/trackers/${boatId}/share-links`).expect(200)).body).toHaveLength(1);
    await (await as(stranger)).delete(`/share-links/${created.id}`).expect(404);
    await o.delete(`/share-links/${created.id}`).expect(204);
    await anonymous().get(`${path}/data`).expect(404);
    await anonymous().get('/s/inconnu/data').expect(404);
  });
});
