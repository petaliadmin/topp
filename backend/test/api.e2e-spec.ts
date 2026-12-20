import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { SignJWT } from 'jose';
import { randomUUID } from 'node:crypto';
import { Client } from 'pg';
import request from 'supertest';
import type { App } from 'supertest/types';
import { AppModule } from '../src/app.module';
import { configureApp } from '../src/setup';

/**
 * Parcours complets contre une vraie base Supabase locale
 * (`supabase start`, migrations appliquées). DATABASE_URL doit y pointer.
 */
const SECRET = 'secret-des-tests-de-bout-en-bout-topp-0123456789';
const SUPABASE_URL = 'http://127.0.0.1:54321';

describe('API Topp', () => {
  let app: INestApplication<App>;
  let db: Client;
  const awa = randomUUID();
  const bara = randomUUID();

  const token = (sub: string) =>
    new SignJWT({ sub, role: 'authenticated' })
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
      post: (url: string, body: Record<string, unknown>) => http.post(url).set('Authorization', bearer).send(body),
      delete: (url: string) => http.delete(url).set('Authorization', bearer),
    };
  };

  const minutesAgo = (m: number) => new Date(Date.now() - m * 60_000).toISOString();

  beforeAll(async () => {
    process.env.SUPABASE_URL = SUPABASE_URL;
    process.env.SUPABASE_JWT_SECRET = SECRET;
    process.env.DOCS_ENABLED = 'true';
    db = new Client({ connectionString: process.env.DATABASE_URL });
    await db.connect();
    await db.query('insert into auth.users (id, phone) values ($1, $2), ($3, $4)', [
      awa, `2217${Date.now() % 1e8}`, bara, `2217${(Date.now() + 1) % 1e8}`,
    ]);

    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    configureApp(app);
    await app.init();
  });

  afterAll(async () => {
    await db?.query('delete from auth.users where id = any($1)', [[awa, bara]]);
    await db?.end();
    await app?.close();
  });

  it('répond sur /health sans connexion', async () => {
    await request(app.getHttpServer()).get('/health').expect(200, { status: 'ok' });
  });

  it('publie sa documentation OpenAPI', async () => {
    const res = await request(app.getHttpServer()).get('/docs-json').expect(200);
    const paths = (res.body as { paths: Record<string, unknown> }).paths;
    expect(Object.keys(paths)).toEqual(
      expect.arrayContaining(['/trackers', '/trackers/{trackerId}/positions']),
    );
  });

  it('refuse un appel sans jeton ou avec un faux jeton', async () => {
    await request(app.getHttpServer()).get('/trackers').expect(401);
    await request(app.getHttpServer())
      .get('/trackers')
      .set('Authorization', 'Bearer pas.un.jeton')
      .expect(401);
  });

  describe('avec deux comptes', () => {
    let phoneId: string;
    let boxId: string;

    it('crée un traceur téléphone avec un identifiant généré', async () => {
      const res = await (await as(awa))
        .post('/trackers', { name: ' Moto de Awa ', type: 'moto', protocol: 'phone', identifier: 'choisi' })
        .expect(201);
      expect(res.body).toMatchObject({ name: 'Moto de Awa', role: 'owner', lastPosition: null });
      expect(res.body.identifier).toMatch(/^topp-[A-Za-z0-9]{16}$/);
      phoneId = res.body.id;
    });

    it('crée un boîtier et refuse un IMEI faux ou déjà suivi', async () => {
      const bar = await as(bara);
      const res = await bar
        .post('/trackers', { name: 'Camion', type: 'truck', protocol: 'gt06', identifier: '490154203237518' })
        .expect(201);
      boxId = res.body.id;
      await bar
        .post('/trackers', { name: 'Faux', type: 'truck', protocol: 'gt06', identifier: '490154203237519' })
        .expect(400);
      await (await as(awa))
        .post('/trackers', { name: 'Copie', type: 'truck', protocol: 'gt06', identifier: '490154203237518' })
        .expect(409);
    });

    it('exige le consentement pour suivre une personne', async () => {
      const a = await as(awa);
      await a.post('/trackers', { name: 'Fatou', type: 'person', protocol: 'phone' }).expect(400);
      await a
        .post('/trackers', { name: 'Fatou', type: 'person', protocol: 'phone', consent: true })
        .expect(201);
    });

    it('rejette les champs inconnus', async () => {
      await (await as(awa))
        .post('/trackers', { name: 'X', type: 'moto', protocol: 'phone', created_by: bara })
        .expect(400);
    });

    it('chacun ne voit que ses traceurs', async () => {
      const awaList = (await (await as(awa)).get('/trackers').expect(200)).body as { id: string }[];
      const baraList = (await (await as(bara)).get('/trackers').expect(200)).body as { id: string }[];
      expect(awaList.map((t) => t.id)).toContain(phoneId);
      expect(awaList.map((t) => t.id)).not.toContain(boxId);
      expect(baraList.map((t) => t.id)).toEqual([boxId]);
    });

    it('enregistre un lot sans doublon et met à jour la dernière position', async () => {
      const a = await as(awa);
      const batch = {
        positions: [
          { recordedAt: minutesAgo(3), lat: 14.791, lng: -16.926, speedKmh: 42, battery: 80 },
          { recordedAt: minutesAgo(2), lat: 14.795, lng: -16.93, speedKmh: 38 },
          { recordedAt: minutesAgo(60 * 24 * 40), lat: 14.7, lng: -17 },
          { recordedAt: minutesAgo(1), lat: 0, lng: 0 },
        ],
      };
      const url = `/trackers/${phoneId}/positions`;
      await a.post(url, batch).expect(200, { accepted: 2, duplicates: 0, rejected: 2 });
      // Après une coupure, le téléphone renvoie le même lot.
      await a.post(url, batch).expect(200, { accepted: 0, duplicates: 2, rejected: 2 });

      const list = (await a.get('/trackers').expect(200)).body as {
        id: string;
        lastPosition: { lat: number; lng: number; speedKmh: number };
      }[];
      const mine = list.find((t) => t.id === phoneId)!;
      expect(mine.lastPosition.lat).toBeCloseTo(14.795, 6);
      expect(mine.lastPosition.lng).toBeCloseTo(-16.93, 6);
      expect(mine.lastPosition.speedKmh).toBe(38);
    });

    it('renvoie le trajet dans l’ordre, au membre seulement', async () => {
      const points = (await (await as(awa)).get(`/trackers/${phoneId}/positions`).expect(200))
        .body as { lat: number; speedKmh: number }[];
      expect(points.map((p) => p.speedKmh)).toEqual([42, 38]);
      expect(points[0]!.lat).toBeCloseTo(14.791, 6);
      await (await as(awa)).get(`/trackers/${phoneId}/positions?since=hier`).expect(400);
      await (await as(bara)).get(`/trackers/${phoneId}/positions`).expect(404);
    });

    it('refuse les positions invalides ou trop nombreuses', async () => {
      const a = await as(awa);
      const url = `/trackers/${phoneId}/positions`;
      await a.post(url, { positions: [{ recordedAt: minutesAgo(1), lat: 91, lng: 0 }] }).expect(400);
      await a.post(url, { positions: [] }).expect(400);
      const many = Array.from({ length: 501 }, (_, i) => ({
        recordedAt: new Date(Date.now() - i * 1000).toISOString(),
        lat: 14.7,
        lng: -17,
      }));
      await a.post(url, { positions: many }).expect(400);
    });

    it('protège les traceurs des autres', async () => {
      const b = await as(bara);
      const point = { positions: [{ recordedAt: minutesAgo(1), lat: 14.7, lng: -17 }] };
      // Bara ne sait même pas que le traceur de Awa existe.
      await b.post(`/trackers/${phoneId}/positions`, point).expect(404);
      await b.delete(`/trackers/${phoneId}`).expect(404);
      // Un boîtier n'envoie pas ses positions par cette route.
      await b.post(`/trackers/${boxId}/positions`, point).expect(403);
      await b.delete('/trackers/pas-un-uuid').expect(400);
    });

    it('une lectrice invitée ne peut pas supprimer', async () => {
      await db.query(
        `insert into public.tracker_members (tracker_id, user_id, role) values ($1, $2, 'viewer')`,
        [boxId, awa],
      );
      await (await as(awa)).delete(`/trackers/${boxId}`).expect(403);
    });

    it('le propriétaire supprime le traceur et ses positions', async () => {
      await (await as(awa)).delete(`/trackers/${phoneId}`).expect(204);
      const left = await db.query('select count(*)::int as n from public.positions where tracker_id = $1', [phoneId]);
      expect(left.rows[0].n).toBe(0);
    });
  });
});
