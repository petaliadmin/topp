import { createServer, Server } from 'node:http';
import { GatewayStats } from './server';
import { PositionStore } from './store';

/** GET /health : 200 si la base répond, sinon 503. Pour l'hébergeur et la supervision. */
export function createHealthServer(store: PositionStore, stats: GatewayStats, startedAt = Date.now()): Server {
  return createServer((request, response) => {
    if (request.method !== 'GET' || request.url !== '/health') {
      response.writeHead(404, { 'content-type': 'application/json' }).end('{"message":"Introuvable"}');
      return;
    }
    store.ping().then(
      () => send(200, 'ok'),
      () => send(503, 'database_unreachable'),
    );
    function send(code: number, status: string) {
      response.writeHead(code, { 'content-type': 'application/json', 'cache-control': 'no-store' });
      response.end(
        JSON.stringify({
          status,
          uptimeS: Math.round((Date.now() - startedAt) / 1000),
          connections: stats.connections,
          positions: stats.positions,
        }),
      );
    }
  });
}
