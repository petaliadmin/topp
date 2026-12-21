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

/** Pâturage carré d'environ 1,1 km de côté près de Dahra. */
const PASTURE = [
  { lat: 15.34, lng: -15.4 },
  { lat: 15.34, lng: -15.39 },
  { lat: 15.35, lng: -15.39 },
  { lat: 15.35, lng: -15.4 },
];
const FIELD = [
  { lat: 15.341, lng: -15.389 },
  { lat: 15.341, lng: -15.384 },
  { lat: 15.346, lng: -15.384 },
  { lat: 15.346, lng: -15.389 },
];

describe('Zones dessinées', () => {
  let app: INestApplication<App>;
  let db: Client;
  const owner = randomUUID();
  const viewer = randomUUID();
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
  const send = async (points: [number, number, number][]) =>
    (await as(owner))
      .post(`/trackers/${herdId}/positions`, {
        positions: points.map(([m, lat, lng]) => ({ recordedAt: at(m), lat, lng })),
      })
      .expect(200);
  const alertKinds = async () =>
    ((await (await as(owner)).get('/alerts').expect(200)).body as { kind: string; zoneName: string }[])
      .filter((a) => a.kind !== 'sos');

  beforeAll(async () => {
    process.env.SUPABASE_URL = SUPABASE_URL;
    process.env.SUPABASE_JWT_SECRET = SECRET;
    db = new Client({ connectionString: process.env.DATABASE_URL });
    await db.connect();
    await db.query('insert into auth.users (id, phone) values ($1, $2), ($3, $4)', [
      owner,
      `2217${(Date.now() + 21) % 1e8}`,
      viewer,
      `2217${(Date.now() + 22) % 1e8}`,
    ]);
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    configureApp(app);
    await app.init();
    const res = await (await as(owner))
      .post('/trackers', { name: 'Troupeau de Samba', type: 'cattle', protocol: 'phone' })
      .expect(201);
    herdId = (res.body as { id: string }).id;
    await db.query(
      `insert into public.tracker_members (tracker_id, user_id, role) values ($1, $2, 'viewer')`,
      [herdId, viewer],
    );
  });

  afterAll(async () => {
    await db?.query('delete from auth.users where id = any($1)', [[owner, viewer]]);
    await db?.end();
    await app?.close();
  });

  it('un pâturage et un champ interdit, avec alertes nommées et sans faux départ', async () => {
    await send([[30, 15.345, -15.395]]);
    const o = await as(owner);
    const pasture = await o
      .post(`/trackers/${herdId}/zones`, { name: 'Pâturage', kind: 'allowed', points: PASTURE })
      .expect(201);
    expect(pasture.body).toMatchObject({
      shape: 'polygon',
      isViolated: false,
      confirmations: 2,
    });
    expect((pasture.body as { points: unknown[] }).points).toHaveLength(4);
    await o
      .post(`/trackers/${herdId}/zones`, { name: 'Champ de Modou', kind: 'forbidden', points: FIELD })
      .expect(201);

    // Un saut isolé du GPS hors du pâturage, puis retour : rien.
    await send([
      [20, 15.345, -15.401],
      [19, 15.345, -15.395],
    ]);
    expect(await alertKinds()).toEqual([]);

    // Le troupeau entre dans le champ et y reste.
    await send([
      [10, 15.343, -15.387],
      [9, 15.344, -15.386],
      [8, 15.345, -15.385],
    ]);
    const alerts = await alertKinds();
    expect(alerts.map((a) => a.kind).sort()).toEqual(['entered_zone', 'left_zone']);
    expect(alerts.find((a) => a.kind === 'entered_zone')!.zoneName).toBe('Champ de Modou');

    const list = (await (await as(viewer)).get('/trackers').expect(200)).body as {
      zones: { name: string; isViolated: boolean }[];
    }[];
    expect(list[0]!.zones.map((z) => [z.name, z.isViolated])).toEqual([
      ['Pâturage', true],
      ['Champ de Modou', true],
    ]);
  });

  it('refuse une forme impossible et laisse le lecteur regarder sans modifier', async () => {
    const o = await as(owner);
    const bowtie = [PASTURE[0], PASTURE[2], PASTURE[1], PASTURE[3]];
    const crossed = await o
      .post(`/trackers/${herdId}/zones`, { name: 'Croisée', kind: 'allowed', points: bowtie })
      .expect(400);
    expect((crossed.body as { message: string }).message).toMatch(/croisent/);
    await o
      .post(`/trackers/${herdId}/zones`, {
        name: 'Deux formes',
        kind: 'allowed',
        points: PASTURE,
        center: PASTURE[0],
        radiusM: 300,
      })
      .expect(400);
    await o
      .post(`/trackers/${herdId}/zones`, {
        name: 'Minuscule',
        kind: 'allowed',
        points: [
          { lat: 15.345, lng: -15.395 },
          { lat: 15.345, lng: -15.39499 },
          { lat: 15.34501, lng: -15.395 },
        ],
      })
      .expect(400);

    const v = await as(viewer);
    expect((await v.get(`/trackers/${herdId}/zones`).expect(200)).body).toHaveLength(2);
    await v
      .post(`/trackers/${herdId}/zones`, { name: 'X', kind: 'allowed', points: PASTURE })
      .expect(403);
  });

  it('modifie et supprime une zone ; la zone ronde reste possible', async () => {
    const o = await as(owner);
    const round = (
      await o
        .post(`/trackers/${herdId}/zones`, {
          name: 'Forage',
          kind: 'forbidden',
          center: { lat: 15.3, lng: -15.3 },
          radiusM: 200,
        })
        .expect(201)
    ).body as { id: string; shape: string };
    expect(round.shape).toBe('circle');

    const moved = await o
      .put(`/zones/${round.id}`, {
        name: 'Forage de Dahra',
        kind: 'forbidden',
        center: { lat: 15.345, lng: -15.385 },
        radiusM: 300,
      })
      .expect(200);
    // Le troupeau est déjà dedans : l'état suit, sans nouvelle alerte.
    expect(moved.body).toMatchObject({ name: 'Forage de Dahra', isViolated: true });
    expect((await alertKinds()).length).toBe(2);

    await (await as(viewer)).delete(`/zones/${round.id}`).expect(403);
    await o.delete(`/zones/${round.id}`).expect(204);
    await o.delete(`/zones/${round.id}`).expect(404);
  });

  it('prévient à l’arrivée quand on le demande, jamais pour une zone interdite', async () => {
    const o = await as(owner);
    const home = await o
      .post(`/trackers/${herdId}/zones`, {
        name: 'Parc de nuit',
        kind: 'allowed',
        center: { lat: 15.3, lng: -15.3 },
        radiusM: 300,
        notifyArrival: true,
      })
      .expect(201);
    expect(home.body).toMatchObject({ notifyArrival: true, isViolated: true });
    const forbidden = await o
      .post(`/trackers/${herdId}/zones`, {
        name: 'Route',
        kind: 'forbidden',
        center: { lat: 15.2, lng: -15.2 },
        radiusM: 300,
        notifyArrival: true,
      })
      .expect(201);
    expect(forbidden.body).toMatchObject({ notifyArrival: false });

    await send([
      [5, 15.3, -15.3],
      [4, 15.3001, -15.3001],
    ]);
    const alerts = (await o.get('/alerts').expect(200)).body as { kind: string; zoneName: string }[];
    expect(alerts.filter((a) => a.kind === 'arrived').map((a) => a.zoneName)).toEqual(['Parc de nuit']);
    await o.delete(`/zones/${(home.body as { id: string }).id}`).expect(204);
    await o.delete(`/zones/${(forbidden.body as { id: string }).id}`).expect(204);
  });

  it('l’ancienne zone unique ne touche pas aux zones dessinées', async () => {
    const o = await as(owner);
    await o.put(`/trackers/${herdId}/geofence`, { lat: 15.345, lng: -15.395, radiusM: 3000 }).expect(200);
    await o.delete(`/trackers/${herdId}/geofence`).expect(204);
    expect((await o.get(`/trackers/${herdId}/zones`).expect(200)).body).toHaveLength(2);
  });
});
