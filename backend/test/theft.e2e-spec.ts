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

describe('Protection contre le vol', () => {
  let app: INestApplication<App>;
  let db: Client;
  const owner = randomUUID();
  let bullId: string;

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
    };
  };
  const at = (minutesAgo: number) => new Date(Date.now() - minutesAgo * 60_000).toISOString();

  beforeAll(async () => {
    process.env.SUPABASE_URL = SUPABASE_URL;
    process.env.SUPABASE_JWT_SECRET = SECRET;
    db = new Client({ connectionString: process.env.DATABASE_URL });
    await db.connect();
    await db.query('insert into auth.users (id, phone) values ($1, $2)', [
      owner,
      `2217${(Date.now() + 41) % 1e8}`,
    ]);
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    configureApp(app);
    await app.init();
    const res = await (await as())
      .post('/trackers', { name: 'Taureau Mbaye', type: 'animal', protocol: 'phone' })
      .expect(201);
    bullId = (res.body as { id: string }).id;
  });

  afterAll(async () => {
    await db?.query('delete from auth.users where id = $1', [owner]);
    await db?.end();
    await app?.close();
  });

  it('se règle, se relit, et refuse des valeurs absurdes', async () => {
    const o = await as();
    await o
      .put(`/trackers/${bullId}/theft-watch`, { speedLimitKmh: 12, silenceMinutes: 120, batteryMinPct: 20 })
      .expect(204);
    const list = (await o.get('/trackers').expect(200)).body as { theftWatch: unknown }[];
    expect(list[0]!.theftWatch).toEqual({ speedLimitKmh: 12, silenceMinutes: 120, batteryMinPct: 20 });

    await o
      .put(`/trackers/${bullId}/theft-watch`, { speedLimitKmh: 2, silenceMinutes: 120, batteryMinPct: 20 })
      .expect(400);
    await o
      .put(`/trackers/${bullId}/theft-watch`, { speedLimitKmh: 12, silenceMinutes: 5, batteryMinPct: 20 })
      .expect(400);
  });

  it('emporté en véhicule, batterie faible, puis muet : trois alertes détaillées', async () => {
    const o = await as();
    await o
      .post(`/trackers/${bullId}/positions`, {
        positions: [
          { recordedAt: at(300), lat: 15.34, lng: -15.4, battery: 80 },
          { recordedAt: at(295), lat: 15.34, lng: -15.348, battery: 80 },
          { recordedAt: at(290), lat: 15.34, lng: -15.302, battery: 19 },
        ],
      })
      .expect(200);
    await db.query('select private.check_silence()');

    const alerts = (await o.get('/alerts').expect(200)).body as {
      kind: string;
      speedKmh: number | null;
      battery: number | null;
      lastSeen: string | null;
    }[];
    const byKind = Object.fromEntries(alerts.map((a) => [a.kind, a]));
    expect(Object.keys(byKind).sort()).toEqual(['low_battery', 'silent', 'speeding']);
    expect(byKind.speeding!.speedKmh).toBeGreaterThan(40);
    expect(byKind.low_battery!.battery).toBe(19);
    expect(byKind.silent!.lastSeen).not.toBeNull();
  });

  it('tout couper laisse le traceur sans protection', async () => {
    const o = await as();
    await o
      .put(`/trackers/${bullId}/theft-watch`, { speedLimitKmh: null, silenceMinutes: null, batteryMinPct: null })
      .expect(204);
    const list = (await o.get('/trackers').expect(200)).body as { theftWatch: unknown }[];
    expect(list[0]!.theftWatch).toBeNull();
  });
});
