import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { SignJWT } from 'jose';
import { randomUUID } from 'node:crypto';
import { Client } from 'pg';
import request from 'supertest';
import type { App } from 'supertest/types';
import { AppModule } from '../src/app.module';
import { configureApp } from '../src/setup';

const SECRET = 'secret-des-tests-de-bout-en-bout-topp-0123456789';
const SUPABASE_URL = 'http://127.0.0.1:54321';

describe('Troupeaux et sentinelles', () => {
  let app: INestApplication<App>;
  let db: Client;
  const owner = randomUUID();
  const neighbour = randomUUID();
  const collars: string[] = [];
  let neighbourCollar: string;
  let herdId: string;

  const as = async (sub: string) => {
    const bearer = `Bearer ${await new SignJWT({ sub })
      .setProtectedHeader({ alg: 'HS256' })
      .setIssuer(`${SUPABASE_URL}/auth/v1`)
      .setAudience('authenticated')
      .setExpirationTime('10m')
      .sign(new TextEncoder().encode(SECRET))}`;
    const http = request(app.getHttpServer());
    return {
      get: (url: string) => http.get(url).set('Authorization', bearer),
      post: (url: string, body: object) => http.post(url).set('Authorization', bearer).send(body),
      put: (url: string, body: object) => http.put(url).set('Authorization', bearer).send(body),
      delete: (url: string) => http.delete(url).set('Authorization', bearer),
    };
  };
  const at = (minutesAgo: number) => new Date(Date.now() - minutesAgo * 60_000).toISOString();
  const herd = { name: 'Troupeau de Samba', species: 'bovins', headCount: 40, isolationM: 500 };

  beforeAll(async () => {
    process.env.SUPABASE_URL = SUPABASE_URL;
    process.env.SUPABASE_JWT_SECRET = SECRET;
    db = new Client({ connectionString: process.env.DATABASE_URL });
    await db.connect();
    await db.query('insert into auth.users (id, phone) values ($1, $2), ($3, $4)', [
      owner,
      `2217${(Date.now() + 51) % 1e8}`,
      neighbour,
      `2217${(Date.now() + 52) % 1e8}`,
    ]);
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    configureApp(app);
    await app.init();
    const o = await as(owner);
    for (const name of ['Collier 1', 'Collier 2', 'Collier 3']) {
      const res = await o.post('/trackers', { name, type: 'animal', protocol: 'phone' }).expect(201);
      collars.push((res.body as { id: string }).id);
    }
    const n = await (await as(neighbour))
      .post('/trackers', { name: 'Chez le voisin', type: 'animal', protocol: 'phone' })
      .expect(201);
    neighbourCollar = (n.body as { id: string }).id;
  });

  afterAll(async () => {
    await db?.query('delete from auth.users where id = any($1)', [[owner, neighbour]]);
    await db?.end();
    await app?.close();
  });

  it('crée un troupeau et y range ses propres colliers seulement', async () => {
    const o = await as(owner);
    const created = await o.post('/herds', herd).expect(201);
    herdId = (created.body as { id: string }).id;
    expect(created.body).toMatchObject({ headCount: 40, isOwner: true, trackerIds: [] });

    const withCollars = await o
      .put(`/herds/${herdId}/trackers`, { trackerIds: [collars[0], collars[1]] })
      .expect(200);
    expect((withCollars.body as { trackerIds: string[] }).trackerIds).toEqual([collars[0], collars[1]]);

    await o.put(`/herds/${herdId}/trackers`, { trackerIds: [collars[0], neighbourCollar] }).expect(403);

    const list = (await o.get('/trackers').expect(200)).body as { id: string; herdId: string | null }[];
    expect(list.find((t) => t.id === collars[0])!.herdId).toBe(herdId);
    expect(list.find((t) => t.id === collars[2])!.herdId).toBeNull();

    expect((await (await as(neighbour)).get('/herds').expect(200)).body).toEqual([]);
    await (await as(neighbour)).put(`/herds/${herdId}`, herd).expect(403);
  });

  it('signale le collier qui s’écarte du troupeau', async () => {
    const o = await as(owner);
    await o
      .post(`/trackers/${collars[1]}/positions`, { positions: [{ recordedAt: at(30), lat: 15.34, lng: -15.401 }] })
      .expect(200);
    await o
      .post(`/trackers/${collars[0]}/positions`, {
        positions: [
          { recordedAt: at(29), lat: 15.341, lng: -15.4 },
          { recordedAt: at(20), lat: 15.345, lng: -15.382 },
          { recordedAt: at(15), lat: 15.346, lng: -15.381 },
        ],
      })
      .expect(200);
    const alerts = (await o.get('/alerts').expect(200)).body as { kind: string; nearestM: number }[];
    expect(alerts.map((a) => a.kind)).toEqual(['isolated']);
    expect(alerts[0]!.nearestM).toBeGreaterThan(1500);
  });

  it('applique les réglages d’un collier à tout le troupeau', async () => {
    const o = await as(owner);
    await o.put(`/herds/${herdId}/trackers`, { trackerIds: collars }).expect(200);
    await o
      .put(`/trackers/${collars[0]}/night-watch`, { from: '20:00', until: '06:00', distanceM: 300 })
      .expect(204);
    await o
      .put(`/trackers/${collars[0]}/theft-watch`, { speedLimitKmh: 12, silenceMinutes: 240, batteryMinPct: 20 })
      .expect(204);
    await o
      .post(`/trackers/${collars[0]}/zones`, {
        name: 'Pâturage',
        kind: 'allowed',
        points: [
          { lat: 15.34, lng: -15.4 },
          { lat: 15.34, lng: -15.39 },
          { lat: 15.35, lng: -15.39 },
        ],
      })
      .expect(201);

    const res = await o.post(`/herds/${herdId}/copy-settings`, { fromTrackerId: collars[0] }).expect(201);
    expect(res.body).toEqual({ updated: 2 });

    const list = (await o.get('/trackers').expect(200)).body as {
      id: string;
      nightWatch: unknown;
      theftWatch: unknown;
      zones: { name: string }[];
    }[];
    for (const id of collars) {
      const t = list.find((x) => x.id === id)!;
      expect(t.nightWatch).toEqual({ from: '20:00', until: '06:00', distanceM: 300 });
      expect(t.theftWatch).toEqual({ speedLimitKmh: 12, silenceMinutes: 240, batteryMinPct: 20 });
      expect(t.zones.map((z) => z.name)).toEqual(['Pâturage']);
    }
    // Deux fois de suite : pas de zones en double.
    await o.post(`/herds/${herdId}/copy-settings`, { fromTrackerId: collars[0] }).expect(201);
    const again = (await o.get(`/trackers/${collars[2]}/zones`).expect(200)).body as unknown[];
    expect(again).toHaveLength(1);
  });

  it('supprimer le troupeau garde les colliers', async () => {
    const o = await as(owner);
    await o.delete(`/herds/${herdId}`).expect(204);
    const list = (await o.get('/trackers').expect(200)).body as { herdId: string | null }[];
    expect(list.filter((t) => t.herdId !== null)).toEqual([]);
    expect(list).toHaveLength(3);
  });
});
