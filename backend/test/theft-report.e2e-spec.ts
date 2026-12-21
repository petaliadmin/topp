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

describe('Dossier de vol et alerte aux voisins', () => {
  let app: INestApplication<App>;
  let db: Client;
  const victim = randomUUID();
  const neighbour = randomUUID();
  const farAway = randomUUID();
  let bullId: string;
  let reportId: string;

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
  const at = (minutesAgo: number) => new Date(Date.now() - minutesAgo * 60_000).toISOString();

  beforeAll(async () => {
    process.env.SUPABASE_URL = SUPABASE_URL;
    process.env.SUPABASE_JWT_SECRET = SECRET;
    process.env.PUBLIC_URL = 'https://topp.example';
    db = new Client({ connectionString: process.env.DATABASE_URL });
    await db.connect();
    const phone = (n: number) => `2217${(Date.now() + n) % 1e8}`;
    await db.query('insert into auth.users (id, phone) values ($1, $2), ($3, $4), ($5, $6)', [
      victim, phone(61), neighbour, phone(62), farAway, phone(63),
    ]);
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    configureApp(app);
    await app.init();
    const v = await as(victim);
    const res = await v.post('/trackers', { name: 'Taureau Mbaye', type: 'animal', protocol: 'phone' }).expect(201);
    bullId = (res.body as { id: string }).id;
    // Paisible au parc, puis emmené vers le nord.
    await v
      .post(`/trackers/${bullId}/positions`, {
        positions: [
          { recordedAt: at(240), lat: 15.34, lng: -15.4 },
          { recordedAt: at(200), lat: 15.341, lng: -15.4 },
          { recordedAt: at(150), lat: 15.39, lng: -15.399, speedKmh: 40 },
          { recordedAt: at(140), lat: 15.45, lng: -15.398, speedKmh: 45 },
        ],
      })
      .expect(200);
    // Le voisin à 8 km s'inscrit ; l'autre est à Kaolack.
    await (await as(neighbour)).put('/community/watch', { lat: 15.4123, lng: -15.4567, radiusKm: 20 }).expect(200);
    await (await as(farAway)).put('/community/watch', { lat: 14.15, lng: -16.07, radiusKm: 20 }).expect(200);
  });

  afterAll(async () => {
    await db?.query('delete from auth.users where id = any($1)', [[victim, neighbour, farAway]]);
    await db?.end();
    await app?.close();
  });

  it('déclare le vol et prévient seulement les voisins proches, sans nom', async () => {
    const v = await as(victim);
    const res = await v
      .post(`/trackers/${bullId}/theft-reports`, {
        since: at(180),
        note: 'Parc ouvert, traces de camion.',
        shareCommunity: true,
      })
      .expect(201);
    reportId = (res.body as { id: string }).id;
    expect(res.body).toMatchObject({ status: 'stolen', sharedWithCommunity: true });

    await v.post(`/trackers/${bullId}/theft-reports`, { shareCommunity: false }).expect(409);
    const list = (await v.get('/trackers').expect(200)).body as { stolen: boolean }[];
    expect(list[0]!.stolen).toBe(true);

    const near = (await (await as(neighbour)).get('/community/alerts').expect(200)).body as Record<
      string,
      unknown
    >[];
    expect(near).toHaveLength(1);
    expect(near[0]).toMatchObject({ label: 'animal', heading: 'nord', status: 'stolen', isOwn: false });
    expect(JSON.stringify(near[0])).not.toMatch(/Mbaye|221/);
    // Zone arrondie au kilomètre.
    expect((near[0]!.lat as number) * 100).toBeCloseTo(Math.round((near[0]!.lat as number) * 100), 6);

    expect((await (await as(farAway)).get('/community/alerts').expect(200)).body).toEqual([]);
    const watch = (await (await as(neighbour)).get('/community/watch').expect(200)).body as { lat: number };
    expect(watch.lat).toBeCloseTo(15.41, 6);
  });

  it('produit un dossier PDF par un lien, puis refuse un lien inconnu', async () => {
    const v = await as(victim);
    const link = (await v.post(`/theft-reports/${reportId}/document`).expect(201)).body as { url: string };
    expect(link.url).toMatch(/^https:\/\/topp\.example\/d\/[A-Za-z0-9_-]{32}$/);
    const path = new URL(link.url).pathname;
    const pdf = await request(app.getHttpServer())
      .get(path)
      .buffer(true)
      .parse((res, done) => {
        const chunks: Buffer[] = [];
        res.on('data', (c: Buffer) => chunks.push(c));
        res.on('end', () => done(null, Buffer.concat(chunks)));
      })
      .expect(200);
    expect(pdf.headers['content-type']).toBe('application/pdf');
    const body = pdf.body as Buffer;
    expect(body.subarray(0, 5).toString()).toBe('%PDF-');
    expect(body.length).toBeGreaterThan(3000);

    await request(app.getHttpServer()).get('/d/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA').expect(404);
    await (await as(neighbour)).post(`/theft-reports/${reportId}/document`).expect(404);
  });

  it('retrouvé : les voisins le voient, et un nouveau vol peut être déclaré', async () => {
    const v = await as(victim);
    const found = await v.put(`/theft-reports/${reportId}/found`).expect(200);
    expect(found.body).toMatchObject({ status: 'found' });
    const near = (await (await as(neighbour)).get('/community/alerts').expect(200)).body as { status: string }[];
    expect(near[0]!.status).toBe('found');
    const list = (await v.get('/trackers').expect(200)).body as { stolen: boolean }[];
    expect(list[0]!.stolen).toBe(false);
    await v.post(`/trackers/${bullId}/theft-reports`, { shareCommunity: false }).expect(201);
    expect((await v.get('/theft-reports').expect(200)).body).toHaveLength(2);
  });

  it('on peut se désinscrire', async () => {
    const n = await as(neighbour);
    await n.delete('/community/watch').expect(204);
    expect((await n.get('/community/alerts').expect(200)).body).toEqual([]);
  });
});
