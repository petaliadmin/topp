/** CRC-16/X-25 (CRC-ITU), utilisé par GT06. */
export function crcX25(data: Buffer): number {
  let crc = 0xffff;
  for (const byte of data) {
    crc ^= byte;
    for (let i = 0; i < 8; i++) crc = crc & 1 ? (crc >>> 1) ^ 0x8408 : crc >>> 1;
  }
  return ~crc & 0xffff;
}

/** CRC-16/IBM (ARC), utilisé par Teltonika. */
export function crc16Ibm(data: Buffer): number {
  let crc = 0;
  for (const byte of data) {
    crc ^= byte;
    for (let i = 0; i < 8; i++) crc = crc & 1 ? (crc >>> 1) ^ 0xa001 : crc >>> 1;
  }
  return crc & 0xffff;
}

/** Ou exclusif de tous les octets, utilisé par JT/T 808. */
export function xor(data: Buffer): number {
  let value = 0;
  for (const byte of data) value ^= byte;
  return value;
}
