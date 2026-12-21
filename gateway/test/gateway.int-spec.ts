import { AddressInfo, connect, Server, Socket } from 'node:net';
import { randomUUID } from 'node:crypto';
import { Pool } from 'pg';
import { silentLogger } from '../src/log';
import { gt06Location, gt06Login, teltonikaImei, teltonikaPacket } from '../src/testing/frames';
import { Protocol } from '../src/protocols/types';
import { createListener, GatewayStats } from '../src/server';
import { PgStore } from '../src/store';

/**
 * De bout en bout : un faux boîtier se connecte en TCP, la passerelle range
 * ses positions, et les déclencheurs de la base lèvent l'alerte de zone.
 */
describe('Passerelle et base', () => {
  const pool = new Pool({ connectionString: process.env.DATABASE_URL });
  const owner = randomUUID();
  const gt06Imei = `86${String(Date.now()).slice(-13)}`;
  const teltonikaImeiValue = `35${String(Date.now() + 1).slice(-13)}`;
  const cobanImei = `35${String(Date.now() + 2).slice(-13)}`;
  const servers: Server[] = [];
  const stats: GatewayStats = { connections: 0, positions: 0 };
  let collar: string;
  let truck: string;
  let moto: string;

  beforeAll(async () => {
    await pool.query('insert into auth.users (id, phone) values ($1, $2)', [owner, `2217${Date.now() % 1e8}`]);
    const insert = `insert into public.trackers (name, type, protocol, identifier, created_by)
                    values ($1, $2, $3, $4, $5) returning id`;
    collar = (await pool.query<{ id: string }>(insert, ['Vache Ndaga', 'animal', 'gt06', gt06Imei, owner])).rows[0]!.id;
    truck = (await pool.query<{ id: string }>(insert, ['Camion', 'truck', 'teltonika', teltonikaImeiValue, owner])).rows[0]!.id;
    moto = (await pool.query<{ id: string }>(insert, ['Moto Jakarta', 'moto', 'gps103', cobanImei, owner])).rows[0]!.id;
    // Pâturage autour de Dahra, confirmé dès la première position dehors.
    await pool.query(
      `insert into public.geofences (tracker_id, name, kind, area, confirmations, is_primary)
       values ($1, 'Pâturage', 'allowed',
               'SRID=4326;POLYGON((-15.40 15.34, -15.39 15.34, -15.39 15.35, -15.40 15.35, -15.40 15.34))', 1, true)`,
      [collar],
    );
  });

  afterAll(async () => {
    for (const server of servers) server.close();
    await pool.query('delete from auth.users where id = $1', [owner]);
    await pool.end();
  });

  async function listen(protocol: Protocol): Promise<number> {
    const server = createListener(protocol, new PgStore(pool), silentLogger, {
      idleTimeoutMs: 10_000,
      maxConnections: 10,
      maxBufferBytes: 64 * 1024,
    }, stats);
    servers.push(server);
    await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
    return (server.address() as AddressInfo).port;
  }

  function open(port: number): Promise<{ socket: Socket; next: (bytes: number) => Promise<Buffer>; ended: Promise<void> }> {
    return new Promise((resolve) => {
      const socket = connect(port, '127.0.0.1', () => resolve({ socket, next, ended }));
      let received = Buffer.alloc(0);
      let waiter: (() => void) | null = null;
      socket.on('data', (chunk) => {
        received = Buffer.concat([received, chunk]);
        waiter?.();
      });
      const ended = new Promise<void>((done) => socket.on('close', () => done()));
      async function next(bytes: number): Promise<Buffer> {
        while (received.length < bytes) await new Promise<void>((done) => (waiter = done));
        const out = received.subarray(0, bytes);
        received = received.subarray(bytes);
        return out;
      }
    });
  }

  async function waitFor<T>(read: () => Promise<T | undefined>): Promise<T> {
    for (let i = 0; i < 50; i++) {
      const value = await read();
      if (value !== undefined) return value;
      await new Promise((r) => setTimeout(r, 100));
    }
    throw new Error('délai dépassé');
  }

  it('GT06 : range la position et déclenche « sortie du pâturage »', async () => {
    const port = await listen('gt06');
    const device = await open(port);
    device.socket.write(gt06Login(gt06Imei));
    expect((await device.next(10))[3]).toBe(0x01); // Accusé de connexion.

    const now = new Date(Math.floor(Date.now() / 1000) * 1000);
    // Dans le pâturage, puis 2 km plus à l'est, dans le champ voisin.
    device.socket.write(gt06Location(new Date(now.getTime() - 60_000), 15.345, -15.395, 0, 0, 2));
    device.socket.write(gt06Location(now, 15.345, -15.375, 6, 90, 3));

    const source = await waitFor(async () => {
      const { rows } = await pool.query<{ n: number; source: string }>(
        `select count(*)::int as n, min(source::text) as source from public.positions where tracker_id = $1`,
        [collar],
      );
      return rows[0]!.n === 2 ? rows[0]!.source : undefined;
    });
    expect(source).toBe('device');
    const alert = await waitFor(async () => {
      const { rows } = await pool.query<{ kind: string }>(
        `select kind::text from public.alerts where tracker_id = $1 and kind = 'left_zone'`,
        [collar],
      );
      return rows[0];
    });
    expect(alert.kind).toBe('left_zone');
    device.socket.end();
  });

  it('GT06 : refuse un boîtier qui n’est enregistré par personne', async () => {
    const port = await listen('gt06');
    const device = await open(port);
    device.socket.write(gt06Login('999999999999999'));
    await device.ended; // Connexion fermée, sans accusé.
  });

  it('Teltonika : accepte l’IMEI, range la position avec la batterie et acquitte', async () => {
    const port = await listen('teltonika');
    const device = await open(port);
    device.socket.write(teltonikaImei(teltonikaImeiValue));
    expect(await device.next(1)).toEqual(Buffer.from([0x01]));
    const at = new Date(Math.floor(Date.now() / 1000) * 1000 - 30_000);
    device.socket.write(teltonikaPacket(at, 14.6937, -17.4441, 48, 77));
    expect(await device.next(4)).toEqual(Buffer.from([0, 0, 0, 1]));
    const { rows } = await pool.query<{ battery: number; speed: number; lat: number }>(
      `select battery, speed_kmh as speed, extensions.st_y(location::extensions.geometry) as lat
         from public.last_positions where tracker_id = $1`,
      [truck],
    );
    expect(rows[0]).toMatchObject({ battery: 77, speed: 48 });
    expect(rows[0]!.lat).toBeCloseTo(14.6937, 4);
    device.socket.end();
  });

  it('GPS103 : connexion notée avant le GPS, puis position rangée', async () => {
    const port = await listen('gps103');
    const device = await open(port);
    device.socket.write(`##,imei:${cobanImei},A;`);
    expect((await device.next(4)).toString()).toBe('LOAD');
    const seen = await waitFor(async () => {
      const { rows } = await pool.query<{ seen: Date | null }>(
        'select device_seen_at as seen from public.trackers where id = $1',
        [moto],
      );
      return rows[0]!.seen ?? undefined;
    });
    expect(Date.now() - seen.getTime()).toBeLessThan(60_000);

    const now = new Date(Date.now() - 20_000);
    const two = (n: number) => String(n).padStart(2, '0');
    const stamp = `${two(now.getUTCFullYear() % 100)}${two(now.getUTCMonth() + 1)}${two(now.getUTCDate())}${two(now.getUTCHours())}${two(now.getUTCMinutes())}${two(now.getUTCSeconds())}`;
    const time = `${two(now.getUTCHours())}${two(now.getUTCMinutes())}${two(now.getUTCSeconds())}.000`;
    device.socket.write(`imei:${cobanImei},tracker,${stamp},,F,${time},A,1447.4600,N,01726.6460,W,20.00,90;`);
    const lat = await waitFor(async () => {
      const { rows } = await pool.query<{ lat: number }>(
        `select extensions.st_y(location::extensions.geometry) as lat from public.last_positions where tracker_id = $1`,
        [moto],
      );
      return rows[0]?.lat;
    });
    expect(lat).toBeCloseTo(14.791, 3);
    device.socket.end();
  });
});
