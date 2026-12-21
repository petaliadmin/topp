import { createServer, Server, Socket } from 'node:net';
import { Codec, Protocol } from './protocols/types';
import { gps103 } from './protocols/gps103';
import { gt06 } from './protocols/gt06';
import { h02 } from './protocols/h02';
import { jt808Codec } from './protocols/jt808';
import { teltonikaCodec } from './protocols/teltonika';
import { DeviceSession } from './session';
import { PositionStore } from './store';
import { Logger } from './log';

/** Un décodeur neuf par connexion : Teltonika et JT/T 808 gardent un état. */
export const CODECS: Record<Protocol, () => Codec> = {
  gt06: () => gt06,
  h02: () => h02,
  teltonika: teltonikaCodec,
  jt808: jt808Codec,
  gps103: () => gps103,
};

export interface ListenerOptions {
  idleTimeoutMs: number;
  maxConnections: number;
  maxBufferBytes: number;
}

export interface GatewayStats {
  connections: number;
  positions: number;
}

/** Serveur TCP d'un protocole. */
export function createListener(
  protocol: Protocol,
  store: PositionStore,
  logger: Logger,
  options: ListenerOptions,
  stats: GatewayStats,
): Server {
  const server = createServer((socket: Socket) => {
    socket.setNoDelay(true);
    socket.setKeepAlive(true, 60_000);
    socket.setTimeout(options.idleTimeoutMs);
    stats.connections++;
    let before = 0;
    const session = new DeviceSession(
      CODECS[protocol](),
      store,
      {
        write: (data) => {
          if (!socket.destroyed) socket.write(data);
        },
        close: () => socket.end(),
      },
      logger,
      options.maxBufferBytes,
    );
    socket.on('data', (chunk: Buffer) => {
      void session.receive(chunk).then(() => {
        stats.positions += session.saved - before;
        before = session.saved;
      });
    });
    socket.on('timeout', () => socket.destroy());
    socket.on('error', () => socket.destroy()); // Coupures réseau : courantes.
    socket.on('close', () => {
      stats.connections--;
      session.close();
    });
  });
  server.maxConnections = options.maxConnections;
  server.on('error', (error) => logger.log('error', 'listener_error', { protocol, message: error.message }));
  return server;
}
