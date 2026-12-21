import { Protocol } from './protocols/types';

export interface GatewayConfig {
  databaseUrl: string;
  host: string;
  ports: Record<Protocol, number>;
  healthPort: number;
  /** Un boîtier muet plus longtemps est déconnecté (il se reconnecte seul). */
  idleTimeoutMs: number;
  maxConnections: number;
  /** Au-delà, le tampon d'une connexion est jugé hostile et la connexion fermée. */
  maxBufferBytes: number;
}

/** Ports par défaut : ceux affichés dans l'application (lib/domain/protocol.dart). */
export const DEFAULT_PORTS: Record<Protocol, number> = {
  gt06: 5023,
  h02: 5013,
  teltonika: 5027,
  jt808: 5015,
  gps103: 5001,
};

function port(env: NodeJS.ProcessEnv, name: string, fallback: number): number {
  const raw = env[name];
  if (raw === undefined || raw === '') return fallback;
  const value = Number(raw);
  if (!Number.isInteger(value) || value < 1 || value > 65_535) {
    throw new Error(`${name} doit être un port entre 1 et 65535.`);
  }
  return value;
}

export function loadConfig(env: NodeJS.ProcessEnv = process.env): GatewayConfig {
  const databaseUrl = env.DATABASE_URL;
  if (!databaseUrl) throw new Error('DATABASE_URL est obligatoire.');
  return {
    databaseUrl,
    host: env.HOST || '0.0.0.0',
    ports: {
      gt06: port(env, 'PORT_GT06', DEFAULT_PORTS.gt06),
      h02: port(env, 'PORT_H02', DEFAULT_PORTS.h02),
      teltonika: port(env, 'PORT_TELTONIKA', DEFAULT_PORTS.teltonika),
      jt808: port(env, 'PORT_JT808', DEFAULT_PORTS.jt808),
      gps103: port(env, 'PORT_GPS103', DEFAULT_PORTS.gps103),
    },
    healthPort: port(env, 'HEALTH_PORT', 8080),
    idleTimeoutMs: Number(env.IDLE_TIMEOUT_MS) || 20 * 60_000,
    maxConnections: Number(env.MAX_CONNECTIONS) || 5_000,
    maxBufferBytes: 64 * 1024,
  };
}
