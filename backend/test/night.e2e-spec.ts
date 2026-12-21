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

/** Enclos d'environ 110 m de côté. */
const PEN = [
  { lat: 15.34, lng: -15.4 },
  { lat: 15.34, lng: -15.399 },
  { lat: 15.341, lng: -15.399 },
  { lat: 15.341, lng: -15.4 },
];

/** Heure du Sénégal (UTC) d'avant-hier soir, ou de la nuit qui suit. */
function dakar(hour: number, minute = 0): string {
  const day = new Date();
  day.setUTCDate(day.getUTCDate() - 2);
  day.setUTCHours(hour, minute, 0, 0);
  if (hour < 12) day.setUTCDate(day.getUTCDate() + 1);
  return day.toISOString();
}

describe('Nuit : enclos et déplacements', () => {
  let app: INestApplication<App>;
  let db: Client;
  const owner = randomUUID();
  let cowId: string;

  const as = async () => {
    const bearer = `Bearer ${await new SignJWT({ sub: owner })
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
  const send = async (points: [string, number, number][]) =>
    (await as())
      .post(`/trackers/${cowId}/positions`, {
        positions: points.map(([recordedAt, lat, lng]) => ({ recordedAt, lat, lng })),
      })
      .expect(200);
  const kinds = async () =>
    ((await (await as()).get('/alerts').expect(200)).body as { kind: string; movedM: number | null }[]);

  beforeAll(async () => {
    process.env.SUPABASE_URL = SUPABASE_URL;
    process.env.SUPABASE_JWT_SECRET = SECRET;
    db = new Client({ connectionString: process.env.DATABASE_URL });
    await db.connect();
    await db.query('insert into auth.users (id, phone) values ($1, $2)', [
      owner,
      `2217${(Date.now() + 31) % 1e8}`,
    ]);
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    configureApp(app);
    await app.init();
    const res = await (await as())
      .post('/trackers', { name: 'Vache Ndaga', type: 'animal', protocol: 'phone' })
      .expect(201);
    cowId = (res.body as { id: string }).id;
  });

  afterAll(async () => {
    await db?.query('delete from auth.users where id = $1', [owner]);
    await db?.end();
    await app?.close();
  });

  it('règle l’enclos de nuit et la surveillance, puis les relit', async () => {
    const o = await as();
    const pen = await o
      .post(`/trackers/${cowId}/zones`, {
        name: 'Enclos',
        kind: 'allowed',
        points: PEN,
        activeFrom: '20:00',
        activeUntil: '06:00',
      })
      .expect(201);
    expect(pen.body).toMatchObject({ activeFrom: '20:00', activeUntil: '06:00' });
    await o
      .put(`/trackers/${cowId}/night-watch`, { from: '20:00', until: '06:00', distanceM: 300 })
      .expect(204);

    const list = (await o.get('/trackers').expect(200)).body as {
      nightWatch: unknown;
      zones: { activeFrom: string }[];
    }[];
    expect(list[0]!.nightWatch).toEqual({ from: '20:00', until: '06:00', distanceM: 300 });
    expect(list[0]!.zones[0]!.activeFrom).toBe('20:00');
  });

  it('pas rentrée à la nuit, puis volée à 2 h : deux alertes, pas plus', async () => {
    await send([
      [dakar(15), 15.345, -15.39],
      [dakar(20, 5), 15.346, -15.389],
      [dakar(20, 10), 15.346, -15.389],
    ]);
    expect((await kinds()).map((a) => a.kind)).toEqual(['left_zone']);

    // Elle rentre : ce n'est pas un déplacement suspect.
    await send([
      [dakar(21), 15.3405, -15.3995],
      [dakar(21, 10), 15.3405, -15.3995],
    ]);
    expect((await kinds()).map((a) => a.kind)).toEqual(['left_zone']);

    await send([
      [dakar(2), 15.345, -15.391],
      [dakar(2, 5), 15.346, -15.39],
      [dakar(2, 10), 15.35, -15.38],
    ]);
    const alerts = await kinds();
    expect(alerts.map((a) => a.kind).sort()).toEqual(['left_zone', 'left_zone', 'night_movement']);
    expect(alerts.find((a) => a.kind === 'night_movement')!.movedM).toBeGreaterThan(900);
  });

  it('refuse des heures incohérentes et s’arrête sur demande', async () => {
    const o = await as();
    await o
      .put(`/trackers/${cowId}/night-watch`, { from: '20:00', until: '20:00', distanceM: 300 })
      .expect(400);
    await o
      .put(`/trackers/${cowId}/night-watch`, { from: '25:00', until: '06:00', distanceM: 300 })
      .expect(400);
    await o
      .post(`/trackers/${cowId}/zones`, {
        name: 'Moitié',
        kind: 'allowed',
        points: PEN,
        activeFrom: '20:00',
      })
      .expect(400);
    await o.delete(`/trackers/${cowId}/night-watch`).expect(204);
    const list = (await o.get('/trackers').expect(200)).body as { nightWatch: unknown }[];
    expect(list[0]!.nightWatch).toBeNull();
  });
});
