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

describe('Santé du troupeau', () => {
  let app: INestApplication<App>;
  let db: Client;
  const owner = randomUUID();
  const neighbour = randomUUID();
  let herdId: string;
  let cowId: string;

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
      post: (url: string, body: object = {}) => http.post(url).set('Authorization', bearer).send(body),
      put: (url: string, body: object = {}) => http.put(url).set('Authorization', bearer).send(body),
      delete: (url: string) => http.delete(url).set('Authorization', bearer),
    };
  };

  beforeAll(async () => {
    process.env.SUPABASE_URL = SUPABASE_URL;
    process.env.SUPABASE_JWT_SECRET = SECRET;
    db = new Client({ connectionString: process.env.DATABASE_URL });
    await db.connect();
    await db.query('insert into auth.users (id, phone) values ($1, $2), ($3, $4)', [
      owner,
      `2217${(Date.now() + 71) % 1e8}`,
      neighbour,
      `2217${(Date.now() + 72) % 1e8}`,
    ]);
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    configureApp(app);
    await app.init();
    const o = await as(owner);
    herdId = ((await o.post('/herds', { name: 'Samba', species: 'bovins', headCount: 40, isolationM: null }).expect(201))
      .body as { id: string }).id;
    cowId = ((await o.post('/trackers', { name: 'Vache Ndaga', type: 'animal', protocol: 'phone' }).expect(201))
      .body as { id: string }).id;
  });

  afterAll(async () => {
    await db?.query('delete from auth.users where id = any($1)', [[owner, neighbour]]);
    await db?.end();
    await app?.close();
  });

  it('règle l’alerte d’immobilité et la relit', async () => {
    const o = await as(owner);
    await o.put(`/trackers/${cowId}/health-watch`, { stillMinutes: 180 }).expect(204);
    await o.put(`/trackers/${cowId}/health-watch`, { stillMinutes: 20 }).expect(400);
    const list = (await o.get('/trackers').expect(200)).body as { stillMinutes: number }[];
    expect(list[0]!.stillMinutes).toBe(180);
    await (await as(neighbour)).put(`/trackers/${cowId}/health-watch`, { stillMinutes: null }).expect(404);
  });

  it('tient le carnet et donne le prochain rappel, la dernière fois comptant seule', async () => {
    const o = await as(owner);
    await o
      .post(`/herds/${herdId}/care`, { kind: 'vaccination', label: 'PPCB', doneOn: '2025-06-01', nextDue: '2026-06-01' })
      .expect(201);
    await o
      .post(`/herds/${herdId}/care`, {
        kind: 'vaccination',
        label: 'ppcb',
        doneOn: '2026-06-03',
        nextDue: '2027-06-03',
        heads: 38,
      })
      .expect(201);
    await o
      .post(`/herds/${herdId}/care`, { kind: 'deworming', label: 'Déparasitage', doneOn: '2026-11-01', nextDue: '2027-02-01' })
      .expect(201);
    await o
      .post(`/herds/${herdId}/care`, { kind: 'vaccination', label: 'X', doneOn: '2026-11-01', nextDue: '2026-10-01' })
      .expect(400);
    const care = (await o.get(`/herds/${herdId}/care`).expect(200)).body as { label: string }[];
    expect(care).toHaveLength(3);
    const herds = (await o.get('/herds').expect(200)).body as { nextCare: unknown }[];
    expect(herds[0]!.nextCare).toEqual({ label: 'Déparasitage', dueOn: '2027-02-01' });

    await (await as(neighbour)).get(`/herds/${herdId}/care`).expect(404);
    await (await as(neighbour))
      .post(`/herds/${herdId}/care`, { kind: 'other', label: 'X', doneOn: '2026-01-01' })
      .expect(403);
  });

  it('partage un forage avec les voisins, qui peuvent le dire à sec', async () => {
    const o = await as(owner);
    const shared = ((await o.post('/water-points', { kind: 'forage', name: 'Forage de Dahra', lat: 15.35, lng: -15.47, shared: true }).expect(201))
      .body as { id: string }).id;
    await o.post('/water-points', { kind: 'mare', name: 'Mare privée', lat: 15.34, lng: -15.4, shared: false }).expect(201);

    const n = await as(neighbour);
    const near = (await n.get('/water-points?lat=15.4&lng=-15.45&radiusKm=30').expect(200)).body as {
      name: string;
      isOwn: boolean;
      distanceKm: number;
    }[];
    expect(near.map((p) => p.name)).toEqual(['Forage de Dahra']);
    expect(near[0]!.distanceKm).toBeGreaterThan(5);
    expect((await n.get('/water-points?lat=14.15&lng=-16.07').expect(200)).body).toEqual([]);

    await n.put(`/water-points/${shared}/status`, { status: 'dry' }).expect(204);
    const mine = (await o.get('/water-points?lat=15.35&lng=-15.47').expect(200)).body as {
      name: string;
      status: string;
    }[];
    expect(mine.find((p) => p.name === 'Forage de Dahra')!.status).toBe('dry');
    expect(mine).toHaveLength(2);
    await n.delete(`/water-points/${shared}`).expect(403);
    await o.delete(`/water-points/${shared}`).expect(204);
  });
});
