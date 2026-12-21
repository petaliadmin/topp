import { crc16Ibm } from './crc';
import { Codec, DecodeResult, DeviceFix, DeviceMessage } from './types';

/** Élément d'entrée/sortie « niveau de batterie » (en %). */
const IO_BATTERY_LEVEL = 113;

/**
 * Teltonika (FMB, TAT, TMT…), codecs 8 et 8 Extended. Le boîtier envoie
 * d'abord son IMEI (2 octets de longueur + texte), attend 01, puis des
 * paquets AVL : 4 zéros, longueur, codec, nombre, enregistrements, nombre,
 * CRC-16/IBM. On répond le nombre d'enregistrements reçus.
 */
export function teltonikaCodec(): Codec {
  let identified = false;
  return {
    protocol: 'teltonika',
    decode(buffer: Buffer): DecodeResult {
      const messages: DeviceMessage[] = [];
      const replies: Buffer[] = [];
      let offset = 0;
      while (offset < buffer.length) {
        const rest = buffer.subarray(offset);
        if (!identified) {
          if (rest.length < 2) break;
          const length = rest.readUInt16BE(0);
          if (length < 8 || length > 20) return { messages, replies, consumed: buffer.length };
          if (rest.length < 2 + length) break;
          const imei = rest.subarray(2, 2 + length).toString('ascii');
          offset += 2 + length;
          if (!/^\d+$/.test(imei)) continue;
          identified = true;
          messages.push({
            kind: 'login',
            identifier: imei,
            accept: Buffer.from([0x01]),
            reject: Buffer.from([0x00]),
          });
          continue;
        }
        if (rest.length < 12) break;
        if (rest.readUInt32BE(0) !== 0) {
          offset++;
          continue;
        }
        const length = rest.readUInt32BE(4);
        if (length < 3 || length > 65_536) {
          offset += 4;
          continue;
        }
        const total = 8 + length + 4;
        if (rest.length < total) break;
        const data = rest.subarray(8, 8 + length);
        offset += total;
        if (crc16Ibm(data) !== rest.readUInt32BE(8 + length)) continue;
        const fixes = readAvl(data);
        if (!fixes) continue;
        for (const fix of fixes) messages.push({ kind: 'fix', fix });
        const ack = Buffer.alloc(4);
        ack.writeUInt32BE(fixes.length);
        replies.push(ack);
      }
      return { messages, replies, consumed: offset };
    },
  };
}

function readAvl(data: Buffer): DeviceFix[] | null {
  const codec = data[0];
  if (codec !== 0x08 && codec !== 0x8e) return null;
  const extended = codec === 0x8e;
  const count = data[1]!;
  let p = 2;
  const fixes: DeviceFix[] = [];
  try {
    for (let i = 0; i < count; i++) {
      const recordedAt = new Date(Number(data.readBigUInt64BE(p)));
      p += 8 + 1; // Priorité.
      const lng = data.readInt32BE(p) / 1e7;
      const lat = data.readInt32BE(p + 4) / 1e7;
      p += 8 + 2; // Altitude.
      const heading = data.readUInt16BE(p);
      const satellites = data[p + 2]!;
      const speedKmh = data.readUInt16BE(p + 3);
      p += 5;
      let battery: number | undefined;
      // Éléments d'E/S : seul le niveau de batterie nous intéresse.
      p += extended ? 2 : 1; // Événement.
      p += extended ? 2 : 1; // Total.
      for (const size of [1, 2, 4, 8]) {
        const n = extended ? data.readUInt16BE(p) : data[p]!;
        p += extended ? 2 : 1;
        for (let j = 0; j < n; j++) {
          const id = extended ? data.readUInt16BE(p) : data[p]!;
          p += extended ? 2 : 1;
          if (id === IO_BATTERY_LEVEL && size === 1) battery = data[p];
          p += size;
        }
      }
      if (extended) {
        const n = data.readUInt16BE(p);
        p += 2;
        for (let j = 0; j < n; j++) {
          const len = data.readUInt16BE(p + 2);
          p += 4 + len;
        }
      }
      fixes.push({ recordedAt, lat, lng, speedKmh, heading: heading % 360, valid: satellites > 0, battery });
    }
  } catch {
    return null; // Enregistrement tronqué : le paquet entier est rejeté.
  }
  if (data[p] !== count) return null;
  return fixes;
}
