import { Codec, DecodeResult, DeviceMessage } from './types';

const KNOTS = 1.852;

/**
 * SinoTrack et autres boîtiers H02, format texte :
 * « *HQ,identifiant,V1,hhmmss,A,ddmm.mmmm,N,dddmm.mmmm,W,nœuds,cap,jjmmaa,état# ».
 * Heures en UTC. Le format binaire « $ » de certains modèles est ignoré.
 */
export const h02: Codec = {
  protocol: 'h02',
  decode(buffer: Buffer): DecodeResult {
    const messages: DeviceMessage[] = [];
    let offset = 0;
    while (offset < buffer.length) {
      const start = buffer.indexOf(0x2a, offset); // « * »
      if (start < 0) {
        offset = buffer.length;
        break;
      }
      const end = buffer.indexOf(0x23, start); // « # »
      if (end < 0) {
        // Trame incomplète ; au-delà de 1 Ko, c'est du bruit.
        offset = buffer.length - start > 1024 ? buffer.length : start;
        break;
      }
      offset = end + 1;
      const message = parse(buffer.subarray(start + 1, end).toString('latin1'));
      if (message) messages.push(message);
    }
    return { messages, replies: [], consumed: offset };
  },
};

function parse(text: string): DeviceMessage | null {
  const parts = text.split(',');
  const identifier = parts[1];
  if (!identifier || !/^\d{6,20}$/.test(identifier)) return null;
  if (parts[2] !== 'V1' || parts.length < 12) return { kind: 'status', identifier };
  const [, , , time, status, lat, ns, lng, ew, knots, course, date] = parts;
  const latitude = nmea(lat!, ns!);
  const longitude = nmea(lng!, ew!);
  if (!time || !date || latitude === null || longitude === null) return null;
  const recordedAt = new Date(
    Date.UTC(
      2000 + Number(date.slice(4, 6)),
      Number(date.slice(2, 4)) - 1,
      Number(date.slice(0, 2)),
      Number(time.slice(0, 2)),
      Number(time.slice(2, 4)),
      Number(time.slice(4, 6)),
    ),
  );
  if (Number.isNaN(recordedAt.getTime())) return null;
  return {
    kind: 'fix',
    identifier,
    fix: {
      recordedAt,
      lat: latitude,
      lng: longitude,
      speedKmh: (Number(knots) || 0) * KNOTS,
      heading: (Number(course) || 0) % 360,
      valid: status === 'A',
    },
  };
}

/** « 1447.4600 », « N » → 14,791 degrés. */
function nmea(value: string, hemisphere: string): number | null {
  const n = Number(value);
  if (!Number.isFinite(n)) return null;
  const degrees = Math.trunc(n / 100);
  const decimal = degrees + (n - degrees * 100) / 60;
  return hemisphere === 'S' || hemisphere === 'W' ? -decimal : decimal;
}
