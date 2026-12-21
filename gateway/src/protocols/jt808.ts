import { xor } from './crc';
import { Codec, DecodeResult, DeviceFix, DeviceMessage, bcd } from './types';

const REGISTER = 0x0100;
const AUTH = 0x0102;
const HEARTBEAT = 0x0002;
const LOCATION = 0x0200;
const BATCH = 0x0704;

/** Les boîtiers JT/T 808 donnent l'heure de Pékin (UTC+8). */
const BEIJING_OFFSET_MS = 8 * 3600_000;

interface Header {
  id: number;
  phone: Buffer;
  /** Format 2019 : un octet de version précède le numéro. */
  version?: number;
  serial: number;
}

/**
 * JT/T 808 (beaucoup de traceurs et colliers 4G). Trames entre deux 0x7E,
 * avec échappement 7D 02 → 7E et 7D 01 → 7D, contrôle par ou exclusif.
 * L'identifiant est le « numéro de téléphone » du boîtier (chiffres BCD).
 */
export function jt808Codec(): Codec {
  let outSerial = 0;
  return {
    protocol: 'jt808',
    decode(buffer: Buffer): DecodeResult {
      const messages: DeviceMessage[] = [];
      const replies: Buffer[] = [];
      let offset = 0;
      while (offset < buffer.length) {
        const start = buffer.indexOf(0x7e, offset);
        if (start < 0) {
          offset = buffer.length;
          break;
        }
        const end = buffer.indexOf(0x7e, start + 1);
        if (end < 0) {
          offset = buffer.length - start > 4096 ? buffer.length : start;
          break;
        }
        if (end === start + 1) {
          offset = end; // Deux délimiteurs collés : le second ouvre la trame.
          continue;
        }
        offset = end + 1;
        const frame = unescape(buffer.subarray(start + 1, end));
        if (frame.length < 13 || xor(frame.subarray(0, -1)) !== frame[frame.length - 1]) continue;
        const parsed = readHeader(frame);
        if (!parsed) continue;
        const { header, body } = parsed;
        const identifier = bcd(header.phone).replace(/^0+/, '') || '0';
        const reply = (id: number, payload: Buffer) => {
          outSerial = (outSerial + 1) & 0xffff;
          replies.push(build(id, header, outSerial, payload));
        };
        const ack = () => {
          const payload = Buffer.alloc(5);
          payload.writeUInt16BE(header.serial, 0);
          payload.writeUInt16BE(header.id, 2);
          payload[4] = 0; // Succès.
          reply(0x8001, payload);
        };
        if (header.id === REGISTER) {
          const payload = Buffer.concat([Buffer.from([header.serial >> 8, header.serial & 0xff, 0]), Buffer.from('topp')]);
          reply(0x8100, payload);
          messages.push({ kind: 'login', identifier });
        } else if (header.id === AUTH || header.id === HEARTBEAT) {
          ack();
          messages.push({ kind: 'login', identifier });
        } else if (header.id === LOCATION) {
          ack();
          const fix = readLocation(body);
          if (fix) messages.push({ kind: 'fix', fix, identifier });
        } else if (header.id === BATCH && body.length >= 3) {
          ack();
          const count = body.readUInt16BE(0);
          let p = 3;
          for (let i = 0; i < count && p + 2 <= body.length; i++) {
            const len = body.readUInt16BE(p);
            const fix = readLocation(body.subarray(p + 2, p + 2 + len));
            if (fix) messages.push({ kind: 'fix', fix, identifier });
            p += 2 + len;
          }
        } else {
          ack();
        }
      }
      return { messages, replies, consumed: offset };
    },
  };
}

function unescape(data: Buffer): Buffer {
  const out: number[] = [];
  for (let i = 0; i < data.length; i++) {
    if (data[i] === 0x7d && i + 1 < data.length) {
      out.push(data[i + 1] === 0x02 ? 0x7e : 0x7d);
      i++;
    } else {
      out.push(data[i]!);
    }
  }
  return Buffer.from(out);
}

function escape(data: Buffer): Buffer {
  const out: number[] = [];
  for (const byte of data) {
    if (byte === 0x7e) out.push(0x7d, 0x02);
    else if (byte === 0x7d) out.push(0x7d, 0x01);
    else out.push(byte);
  }
  return Buffer.from(out);
}

function readHeader(frame: Buffer): { header: Header; body: Buffer } | null {
  const id = frame.readUInt16BE(0);
  const props = frame.readUInt16BE(2);
  const bodyLength = props & 0x03ff;
  const v2019 = (props & 0x4000) !== 0;
  let p = 4;
  let version: number | undefined;
  if (v2019) version = frame[p++];
  const phoneLength = v2019 ? 10 : 6;
  const phone = frame.subarray(p, p + phoneLength);
  p += phoneLength;
  const serial = frame.readUInt16BE(p);
  p += 2;
  if (props & 0x2000) p += 4; // Sous-paquets.
  const body = frame.subarray(p, frame.length - 1);
  if (body.length !== bodyLength) return null;
  return { header: { id, phone, version, serial }, body };
}

function build(id: number, request: Header, serial: number, body: Buffer): Buffer {
  const v2019 = request.version !== undefined;
  const head = Buffer.alloc(4);
  head.writeUInt16BE(id, 0);
  head.writeUInt16BE((body.length & 0x03ff) | (v2019 ? 0x4000 : 0), 2);
  const serialBytes = Buffer.from([serial >> 8, serial & 0xff]);
  const raw = Buffer.concat([
    head,
    v2019 ? Buffer.from([request.version!]) : Buffer.alloc(0),
    request.phone,
    serialBytes,
    body,
  ]);
  return Buffer.concat([Buffer.from([0x7e]), escape(Buffer.concat([raw, Buffer.from([xor(raw)])])), Buffer.from([0x7e])]);
}

/** Alarme, état, latitude, longitude, altitude, vitesse, cap, heure BCD. */
function readLocation(body: Buffer): DeviceFix | null {
  if (body.length < 28) return null;
  const status = body.readUInt32BE(4);
  let lat = body.readUInt32BE(8) / 1e6;
  let lng = body.readUInt32BE(12) / 1e6;
  if (status & 0x04) lat = -lat; // Bit 2 : sud.
  if (status & 0x08) lng = -lng; // Bit 3 : ouest.
  const t = bcd(body.subarray(22, 28));
  const local = Date.UTC(
    2000 + Number(t.slice(0, 2)),
    Number(t.slice(2, 4)) - 1,
    Number(t.slice(4, 6)),
    Number(t.slice(6, 8)),
    Number(t.slice(8, 10)),
    Number(t.slice(10, 12)),
  );
  if (Number.isNaN(local)) return null;
  return {
    recordedAt: new Date(local - BEIJING_OFFSET_MS),
    lat,
    lng,
    speedKmh: body.readUInt16BE(18) / 10,
    heading: body.readUInt16BE(20) % 360,
    valid: (status & 0x02) !== 0, // Bit 1 : position établie.
  };
}
