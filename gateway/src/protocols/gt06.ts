import { crcX25 } from './crc';
import { Codec, DecodeResult, DeviceFix, DeviceMessage, VOLTAGE_LEVEL_PERCENT } from './types';

const LOGIN = 0x01;
const LOCATION = new Set([0x12, 0x22, 0xa0]);
const ALARM = new Set([0x16, 0x26]);
const STATUS = 0x13;
const HEARTBEAT_4G = 0x23;

/** Réponse courte « 78 78 05 type série CRC 0D 0A ». */
export function gt06Reply(type: number, serial: number): Buffer {
  const body = Buffer.from([0x05, type, serial >> 8, serial & 0xff]);
  const crc = crcX25(body);
  return Buffer.concat([Buffer.from([0x78, 0x78]), body, Buffer.from([crc >> 8, crc & 0xff, 0x0d, 0x0a])]);
}

/**
 * Concox, Jimi et clones GT06 (beaucoup de colliers solaires chinois).
 * Trame : 78 78 longueur type contenu série CRC 0D 0A, ou 79 79 avec une
 * longueur sur deux octets. Les heures sont en UTC (réglage « GMT,E,0# »).
 */
export const gt06: Codec = {
  protocol: 'gt06',
  decode(buffer: Buffer): DecodeResult {
    const messages: DeviceMessage[] = [];
    const replies: Buffer[] = [];
    let offset = 0;
    while (offset + 5 <= buffer.length) {
      const start = buffer.subarray(offset);
      const short = start[0] === 0x78 && start[1] === 0x78;
      const long = start[0] === 0x79 && start[1] === 0x79;
      if (!short && !long) {
        offset++; // Octet parasite : on cherche le début suivant.
        continue;
      }
      const length = short ? start[2]! : start.readUInt16BE(2);
      const header = short ? 3 : 4;
      const total = header + length + 2;
      if (length < 5 || length > 1024) {
        offset += 2;
        continue;
      }
      if (start.length < total) break; // Trame incomplète : on attend la suite.
      const frame = start.subarray(0, total);
      offset += total;
      const crcAt = total - 4;
      if (crcX25(frame.subarray(2, crcAt)) !== frame.readUInt16BE(crcAt)) continue;

      const type = frame[header]!;
      const content = frame.subarray(header + 1, crcAt - 2);
      const serial = frame.readUInt16BE(crcAt - 2);

      if (type === LOGIN && content.length >= 8) {
        const id = content.subarray(0, 8).toString('hex');
        messages.push({ kind: 'login', identifier: id.replace(/^0/, '') });
        replies.push(gt06Reply(type, serial));
      } else if (LOCATION.has(type) || ALARM.has(type)) {
        const fix = readLocation(content);
        if (fix) messages.push({ kind: 'fix', fix });
        if (ALARM.has(type)) replies.push(gt06Reply(type, serial));
      } else if (type === STATUS && content.length >= 2) {
        messages.push({ kind: 'status', battery: VOLTAGE_LEVEL_PERCENT[content[1]!] });
        replies.push(gt06Reply(type, serial));
      } else if (type === HEARTBEAT_4G && content.length >= 3) {
        // Tension en centièmes de volt : 3,4 V vide, 4,2 V pleine.
        const volts = content.readUInt16BE(1) / 100;
        const battery = Math.round(Math.min(Math.max((volts - 3.4) / 0.8, 0), 1) * 100);
        messages.push({ kind: 'status', battery });
        replies.push(gt06Reply(type, serial));
      }
    }
    return { messages, replies, consumed: offset };
  },
};

/** Date, nombre de satellites, latitude, longitude, vitesse, cap et drapeaux. */
function readLocation(content: Buffer): DeviceFix | null {
  if (content.length < 18) return null;
  const [yy, mo, dd, hh, mi, ss] = content.subarray(0, 6);
  const recordedAt = new Date(Date.UTC(2000 + yy!, mo! - 1, dd, hh, mi, ss));
  if (Number.isNaN(recordedAt.getTime())) return null;
  const flags = content.readUInt16BE(16);
  let lat = content.readUInt32BE(7) / 1_800_000;
  let lng = content.readUInt32BE(11) / 1_800_000;
  if (!(flags & 0x0400)) lat = -lat; // Bit 10 : nord.
  if (flags & 0x0800) lng = -lng; // Bit 11 : ouest.
  return {
    recordedAt,
    lat,
    lng,
    speedKmh: content[15]!,
    heading: flags & 0x03ff,
    valid: (flags & 0x1000) !== 0, // Bit 12 : position GPS établie.
  };
}
