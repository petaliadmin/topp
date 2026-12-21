import { Codec, DecodeResult, DeviceMessage } from './types';

const KNOTS = 1.852;

/**
 * Coban TK103 / GPS103 et clones, format texte terminé par « ; » :
 * - connexion « ##,imei:359586015829802,A; » → réponse « LOAD » ;
 * - battement de cœur « 359586015829802; » → réponse « ON » ;
 * - position « imei:IMEI,tracker,AAMMJJhhmm[ss],,F,hhmmss.sss,A,ddmm.mmmm,N,dddmm.mmmm,W,nœuds,cap; ».
 * La date vient du 3e champ (heure du boîtier, réglée en UTC par
 * « time zone…0 »), l'heure du 6e (heure GPS, toujours UTC).
 */
export const gps103: Codec = {
  protocol: 'gps103',
  decode(buffer: Buffer): DecodeResult {
    const messages: DeviceMessage[] = [];
    const replies: Buffer[] = [];
    let offset = 0;
    while (offset < buffer.length) {
      const end = buffer.indexOf(0x3b, offset); // « ; »
      if (end < 0) {
        if (buffer.length - offset > 1024) offset = buffer.length; // Bruit.
        break;
      }
      const text = buffer.subarray(offset, end).toString('latin1').trim();
      offset = end + 1;
      if (!text) continue;
      const login = /^##,imei:(\d{15}),A$/.exec(text);
      if (login) {
        messages.push({ kind: 'login', identifier: login[1]! });
        replies.push(Buffer.from('LOAD'));
        continue;
      }
      if (/^\d{15}$/.test(text)) {
        messages.push({ kind: 'status', identifier: text });
        replies.push(Buffer.from('ON'));
        continue;
      }
      const position = parsePosition(text);
      if (position) messages.push(position);
    }
    return { messages, replies, consumed: offset };
  },
};

function parsePosition(text: string): DeviceMessage | null {
  const parts = text.split(',');
  const imei = /^imei:(\d{15})$/.exec(parts[0] ?? '')?.[1];
  if (!imei || parts.length < 12) return null;
  const [, , stamp, , gpsKind, time, status, lat, ns, lng, ew, knots, course] = parts;
  if (!stamp || !/^\d{10,12}$/.test(stamp) || !time || !/^\d{6}/.test(time)) return null;
  const latitude = nmea(lat ?? '', ns ?? '');
  const longitude = nmea(lng ?? '', ew ?? '');
  if (latitude === null || longitude === null) return null;
  const recordedAt = new Date(
    Date.UTC(
      2000 + Number(stamp.slice(0, 2)),
      Number(stamp.slice(2, 4)) - 1,
      Number(stamp.slice(4, 6)),
      Number(time.slice(0, 2)),
      Number(time.slice(2, 4)),
      Number(time.slice(4, 6)),
    ),
  );
  if (Number.isNaN(recordedAt.getTime())) return null;
  return {
    kind: 'fix',
    identifier: imei,
    fix: {
      recordedAt,
      lat: latitude,
      lng: longitude,
      speedKmh: (Number(knots) || 0) * KNOTS,
      heading: (Number(course) || 0) % 360,
      // « F » : position GPS ; « L » : seulement les antennes, trop imprécis.
      valid: gpsKind === 'F' && status === 'A',
    },
  };
}

function nmea(value: string, hemisphere: string): number | null {
  if (!/^\d+(\.\d+)?$/.test(value)) return null;
  const n = Number(value);
  const degrees = Math.trunc(n / 100);
  const decimal = degrees + (n - degrees * 100) / 60;
  return hemisphere === 'S' || hemisphere === 'W' ? -decimal : decimal;
}
