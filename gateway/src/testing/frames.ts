/**
 * Fabrique des trames de boîtiers pour les tests (jamais utilisé en production).
 */
import { crc16Ibm, crcX25, xor } from '../protocols/crc';

/** Fabrique une trame 0x12 pour une position donnée. */
export function gt06Location(date: Date, lat: number, lng: number, speed: number, course: number, serial = 1): Buffer {
  const content = Buffer.alloc(26);
  content.set([
    date.getUTCFullYear() - 2000,
    date.getUTCMonth() + 1,
    date.getUTCDate(),
    date.getUTCHours(),
    date.getUTCMinutes(),
    date.getUTCSeconds(),
    0xc9,
  ]);
  content.writeUInt32BE(Math.round(Math.abs(lat) * 1_800_000), 7);
  content.writeUInt32BE(Math.round(Math.abs(lng) * 1_800_000), 11);
  content[15] = speed;
  let flags = 0x1000 | (course & 0x3ff);
  if (lat >= 0) flags |= 0x0400;
  if (lng < 0) flags |= 0x0800;
  content.writeUInt16BE(flags, 16);
  return frame(0x12, content, serial);
}

export function gt06Login(imei: string, serial = 1): Buffer {
  return frame(0x01, Buffer.from(imei.padStart(16, '0'), 'hex'), serial);
}

export function frame(type: number, content: Buffer, serial: number): Buffer {
  const body = Buffer.concat([Buffer.from([content.length + 5, type]), content, Buffer.from([serial >> 8, serial & 0xff])]);
  const crc = crcX25(body);
  return Buffer.concat([Buffer.from([0x78, 0x78]), body, Buffer.from([crc >> 8, crc & 0xff, 0x0d, 0x0a])]);
}

export function teltonikaImei(imei: string): Buffer {
  const length = Buffer.alloc(2);
  length.writeUInt16BE(imei.length);
  return Buffer.concat([length, Buffer.from(imei, 'ascii')]);
}

export function teltonikaPacket(date: Date, lat: number, lng: number, speed: number, battery: number): Buffer {
  const record = Buffer.alloc(8 + 1 + 15 + 8); // horodatage, priorité, GPS, E/S
  let p = 0;
  record.writeBigUInt64BE(BigInt(date.getTime()), p);
  p += 9;
  record.writeInt32BE(Math.round(lng * 1e7), p);
  record.writeInt32BE(Math.round(lat * 1e7), p + 4);
  record.writeUInt16BE(20, p + 8); // altitude
  record.writeUInt16BE(90, p + 10); // cap
  record[p + 12] = 9; // satellites
  record.writeUInt16BE(speed, p + 13);
  p += 15;
  record.set([0, 1, 1, 113, battery, 0, 0, 0], p);
  const data = Buffer.concat([Buffer.from([0x08, 1]), record, Buffer.from([1])]);
  const head = Buffer.alloc(8);
  head.writeUInt32BE(data.length, 4);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc16Ibm(data));
  return Buffer.concat([head, data, crc]);
}

export function jt808Frame(id: number, phone: string, serial: number, body: Buffer): Buffer {
  const head = Buffer.alloc(12);
  head.writeUInt16BE(id, 0);
  head.writeUInt16BE(body.length, 2);
  Buffer.from(phone.padStart(12, '0'), 'hex').copy(head, 4);
  head.writeUInt16BE(serial, 10);
  const raw = Buffer.concat([head, body]);
  const all = Buffer.concat([raw, Buffer.from([xor(raw)])]);
  const out: number[] = [0x7e];
  for (const b of all) {
    if (b === 0x7e) out.push(0x7d, 0x02);
    else if (b === 0x7d) out.push(0x7d, 0x01);
    else out.push(b);
  }
  out.push(0x7e);
  return Buffer.from(out);
}

/** Corps 0x0200 ; heure donnée en UTC, convertie en heure de Pékin. */
export function jt808Location(date: Date, lat: number, lng: number, speedKmh: number, heading: number): Buffer {
  const body = Buffer.alloc(28);
  let status = 0x02;
  if (lat < 0) status |= 0x04;
  if (lng < 0) status |= 0x08;
  body.writeUInt32BE(status, 4);
  body.writeUInt32BE(Math.round(Math.abs(lat) * 1e6), 8);
  body.writeUInt32BE(Math.round(Math.abs(lng) * 1e6), 12);
  body.writeUInt16BE(Math.round(speedKmh * 10), 18);
  body.writeUInt16BE(heading, 20);
  const beijing = new Date(date.getTime() + 8 * 3600_000);
  const two = (n: number) => String(n).padStart(2, '0');
  const time = [
    beijing.getUTCFullYear() % 100,
    beijing.getUTCMonth() + 1,
    beijing.getUTCDate(),
    beijing.getUTCHours(),
    beijing.getUTCMinutes(),
    beijing.getUTCSeconds(),
  ]
    .map(two)
    .join('');
  Buffer.from(time, 'hex').copy(body, 22);
  return body;
}
