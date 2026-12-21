/** Protocoles reçus par la passerelle, mêmes noms que dans la base. */
export type Protocol = 'gt06' | 'jt808' | 'h02' | 'teltonika' | 'gps103';

/** Position lue dans une trame, avant tout contrôle de vraisemblance. */
export interface DeviceFix {
  recordedAt: Date;
  lat: number;
  lng: number;
  speedKmh: number;
  heading: number;
  /** Faux si le boîtier dit lui-même ne pas avoir de position GPS. */
  valid: boolean;
  battery?: number;
}

export type DeviceMessage =
  /** Le boîtier s'annonce. `reject`, s'il existe, est envoyé s'il est inconnu. */
  | { kind: 'login'; identifier: string; accept?: Buffer; reject?: Buffer }
  /** Une position ; `identifier` quand chaque trame porte l'identifiant. */
  | { kind: 'fix'; fix: DeviceFix; identifier?: string }
  /** État du boîtier sans position (batterie). */
  | { kind: 'status'; battery?: number; identifier?: string };

export interface DecodeResult {
  messages: DeviceMessage[];
  /** Réponses à renvoyer au boîtier, dans l'ordre. */
  replies: Buffer[];
  /** Octets entièrement traités, à retirer du tampon. */
  consumed: number;
}

/** Décodeur d'un protocole : lit toutes les trames complètes du tampon. */
export interface Codec {
  readonly protocol: Protocol;
  decode(buffer: Buffer): DecodeResult;
}

/** BCD « 0x21 0x12 » → « 2112 ». */
export function bcd(buffer: Buffer): string {
  return buffer.toString('hex');
}

/** Niveau de tension GT06 (0 à 6) en pourcentage approché. */
export const VOLTAGE_LEVEL_PERCENT = [0, 5, 10, 25, 50, 75, 100] as const;
