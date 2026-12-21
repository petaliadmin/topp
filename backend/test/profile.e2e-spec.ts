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

describe('Profil et domaine', () => {
  let app: INestApplication<App>;
  let db: Client;
  const user = randomUUID();

  const bearer = async () =>
    `Bearer ${await new SignJWT({ sub: user })
      .setProtectedHeader({ alg: 'HS256' })
      .setIssuer(`${SUPABASE_URL}/auth/v1`)
      .setAudience('authenticated')
      .setExpirationTime('10m')
      .sign(new TextEncoder().encode(SECRET))}`;

  beforeAll(async () => {
    process.env.SUPABASE_URL = SUPABASE_URL;
    process.env.SUPABASE_JWT_SECRET = SECRET;
    db = new Client({ connectionString: process.env.DATABASE_URL });
    await db.connect();
    await db.query('insert into auth.users (id, phone) values ($1, $2)', [
      user,
      `2217${Date.now() % 1e8}`,
    ]);
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    configureApp(app);
    await app.init();
  });

  afterAll(async () => {
    await db?.query('delete from auth.users where id = $1', [user]);
    await db?.end();
    await app?.close();
  });

  it('aucun domaine tant que rien n’est choisi', async () => {
    const res = await request(app.getHttpServer())
      .get('/me')
      .set('Authorization', await bearer())
      .expect(200);
    expect(res.body).toEqual({ domain: null, domainUpdatedAt: null });
  });

  it('garde le domaine choisi et refuse un domaine inconnu', async () => {
    const auth = await bearer();
    const http = request(app.getHttpServer());
    await http.put('/me').set('Authorization', auth).send({ domain: 'elevage' }).expect(200);
    await http.put('/me').set('Authorization', auth).send({ domain: 'chasse' }).expect(400);
    const res = await http.get('/me').set('Authorization', auth).expect(200);
    expect((res.body as { domain: string }).domain).toBe('elevage');
  });

  it('accepte un animal seul comme traceur', async () => {
    await request(app.getHttpServer())
      .post('/trackers')
      .set('Authorization', await bearer())
      .send({ name: 'Vache Ndaga', type: 'animal', protocol: 'phone' })
      .expect(201);
  });

  it('demande une connexion', async () => {
    await request(app.getHttpServer()).get('/me').expect(401);
  });
});
