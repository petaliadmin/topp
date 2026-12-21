import { cleanFix, maskIdentifier } from './rules';
import { Codec, DeviceFix, DeviceMessage } from './protocols/types';
import { Logger } from './log';
import { PositionStore } from './store';

const MAX_BYTES_BEFORE_LOGIN = 4096;

export interface SessionOutput {
  write(data: Buffer): void;
  close(): void;
}

/**
 * Une connexion d'un boîtier : découpe les trames, reconnaît le boîtier,
 * range ses positions. Indépendante du réseau pour être testée sans socket.
 */
export class DeviceSession {
  private buffer: Buffer = Buffer.alloc(0);
  private trackerId: string | null = null;
  private identifier: string | null = null;
  private battery: number | undefined;
  private closed = false;
  private receivedBeforeLogin = 0;
  /** Les trames sont traitées une par une, dans l'ordre d'arrivée. */
  private queue: Promise<void> = Promise.resolve();
  saved = 0;

  constructor(
    private readonly codec: Codec,
    private readonly store: PositionStore,
    private readonly output: SessionOutput,
    private readonly logger: Logger,
    private readonly maxBufferBytes = 64 * 1024,
    private readonly now: () => Date = () => new Date(),
  ) {}

  /** Données reçues ; la promesse se résout quand elles sont rangées. */
  receive(chunk: Buffer): Promise<void> {
    this.queue = this.queue.then(() => this.process(chunk)).catch((error: unknown) => {
      this.logger.log('error', 'session_error', {
        protocol: this.codec.protocol,
        message: error instanceof Error ? error.message : String(error),
      });
      this.close();
    });
    return this.queue;
  }

  private async process(chunk: Buffer): Promise<void> {
    if (this.closed) return;
    if (!this.trackerId) {
      this.receivedBeforeLogin += chunk.length;
      // Un vrai boîtier se présente dès ses premiers octets.
      if (this.receivedBeforeLogin > MAX_BYTES_BEFORE_LOGIN) {
        this.logger.log('warn', 'no_login', { protocol: this.codec.protocol });
        this.close();
        return;
      }
    }
    this.buffer = this.buffer.length ? Buffer.concat([this.buffer, chunk]) : chunk;
    const { messages, replies, consumed } = this.codec.decode(this.buffer);
    this.buffer = this.buffer.subarray(consumed);
    if (this.buffer.length > this.maxBufferBytes) {
      this.logger.log('warn', 'buffer_overflow', { protocol: this.codec.protocol });
      this.close();
      return;
    }

    const fixes: DeviceFix[] = [];
    for (const message of messages) {
      if (message.kind === 'login') {
        const known = await this.identify(message.identifier);
        const answer = known ? message.accept : message.reject;
        if (answer) this.output.write(answer);
        if (!known) {
          // Les réponses déjà préparées (accusé GT06) ne partent pas.
          this.close();
          return;
        }
        continue;
      }
      if (message.identifier && !(await this.identify(message.identifier))) {
        this.close();
        return;
      }
      this.collect(message, fixes);
    }
    if (fixes.length > 0) {
      if (!this.trackerId) {
        // Position avant connexion : le boîtier n'a pas suivi le protocole.
        this.close();
        return;
      }
      this.saved += await this.store.savePositions(this.trackerId, fixes);
    }
    // Accusés de réception après l'enregistrement : si la base échoue, le
    // boîtier n'est pas acquitté, garde ses positions et les renverra.
    for (const reply of replies) this.output.write(reply);
  }

  private collect(message: DeviceMessage, fixes: DeviceFix[]): void {
    if (message.kind === 'status') {
      if (message.battery !== undefined) this.battery = message.battery;
      return;
    }
    if (message.kind !== 'fix') return;
    if (message.fix.battery !== undefined) this.battery = message.fix.battery;
    const clean = cleanFix({ ...message.fix, battery: message.fix.battery ?? this.battery }, this.now());
    if (clean) fixes.push(clean);
  }

  /** Vrai si l'identifiant correspond à un boîtier enregistré dans Topp. */
  private async identify(identifier: string): Promise<boolean> {
    if (this.identifier === identifier && this.trackerId) return true;
    if (this.identifier !== null && this.identifier !== identifier) {
      // Une connexion = un boîtier : un autre identifiant est suspect.
      this.logger.log('warn', 'identifier_changed', { protocol: this.codec.protocol });
      return false;
    }
    const id = await this.store.findTracker(this.codec.protocol, identifier);
    this.identifier = identifier;
    this.trackerId = id;
    if (id) await this.store.markSeen(id);
    this.logger.log(id ? 'info' : 'warn', id ? 'device_connected' : 'unknown_device', {
      protocol: this.codec.protocol,
      device: maskIdentifier(identifier),
    });
    return id !== null;
  }

  close(): void {
    if (this.closed) return;
    this.closed = true;
    this.output.close();
  }

  get isClosed(): boolean {
    return this.closed;
  }
}
