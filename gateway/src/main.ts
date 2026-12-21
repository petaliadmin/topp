import { Pool } from 'pg';
import { Server } from 'node:net';
import { loadConfig } from './config';
import { createHealthServer } from './health';
import { jsonLogger } from './log';
import { Protocol } from './protocols/types';
import { createListener, GatewayStats } from './server';
import { PgStore } from './store';

async function main(): Promise<void> {
  const config = loadConfig();
  const pool = new Pool({
    connectionString: config.databaseUrl,
    max: 10,
    idleTimeoutMillis: 30_000,
    connectionTimeoutMillis: 10_000,
    // Le chiffrement se règle dans l'adresse (sslmode), comme pour l'API.
  });
  pool.on('error', (error) => jsonLogger.log('error', 'database_error', { message: error.message }));
  const store = new PgStore(pool);
  await store.ping();

  const stats: GatewayStats = { connections: 0, positions: 0 };
  const servers: Server[] = [];
  for (const [protocol, port] of Object.entries(config.ports) as [Protocol, number][]) {
    const server = createListener(protocol, store, jsonLogger, config, stats);
    server.listen(port, config.host, () => jsonLogger.log('info', 'listening', { protocol, port }));
    servers.push(server);
  }
  const health = createHealthServer(store, stats);
  health.listen(config.healthPort, config.host);

  const stop = (signal: string) => {
    jsonLogger.log('info', 'stopping', { signal });
    for (const server of servers) server.close();
    health.close();
    void pool.end().finally(() => process.exit(0));
    setTimeout(() => process.exit(0), 10_000).unref();
  };
  process.on('SIGTERM', () => stop('SIGTERM'));
  process.on('SIGINT', () => stop('SIGINT'));
}

main().catch((error: unknown) => {
  jsonLogger.log('error', 'startup_failed', { message: error instanceof Error ? error.message : String(error) });
  process.exit(1);
});
