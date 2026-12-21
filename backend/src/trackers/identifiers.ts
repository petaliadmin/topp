export const TRACKER_TYPES = [
  'moto', 'car', 'truck', 'cattle', 'animal', 'boat', 'parcel', 'tractor', 'person',
] as const;
export type TrackerType = (typeof TRACKER_TYPES)[number];

export const PROTOCOLS = ['phone', 'gt06', 'h02', 'gps103', 'teltonika', 'jt808', 'osmand'] as const;
export type Protocol = (typeof PROTOCOLS)[number];

/** Les mêmes règles que l'application (lib/domain/protocol.dart). */
const IMEI_PROTOCOLS: ReadonlySet<Protocol> = new Set(['gt06', 'gps103', 'teltonika']);

/** Contrôle de Luhn : détecte la plupart des fautes de saisie d'un IMEI. */
export function isValidImei(value: string): boolean {
  if (!/^\d{15}$/.test(value)) return false;
  let sum = 0;
  for (let i = 0; i < 15; i++) {
    let digit = Number(value[i]);
    if (i % 2 === 1) {
      digit *= 2;
      if (digit > 9) digit -= 9;
    }
    sum += digit;
  }
  return sum % 10 === 0;
}

export function isValidIdentifier(protocol: Protocol, value: string): boolean {
  if (protocol === 'phone') return false; // généré par le serveur
  if (IMEI_PROTOCOLS.has(protocol)) return isValidImei(value);
  return /^[A-Za-z0-9_-]{4,32}$/.test(value);
}
