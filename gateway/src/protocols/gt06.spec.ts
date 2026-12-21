import { crcX25 } from './crc';
import { frame, gt06Location } from '../testing/frames';
import { gt06, gt06Reply } from './gt06';

const hex = (s: string) => Buffer.from(s.replace(/\s/g, ''), 'hex');

/** Exemples tirés de la documentation Concox GT06. */
const LOGIN = hex('78 78 0D 01 01 23 45 67 89 01 23 45 00 01 8C DD 0D 0A');
const LOCATION = hex(
  '78 78 1F 12 0B 08 1D 11 2E 10 CF 02 7A C7 EB 0C 46 58 49 00 14 8F 01 CC 00 28 7D 00 1F B8 00 03 80 81 0D 0A',
);

describe('GT06', () => {
  it('vérifie le CRC des exemples du constructeur', () => {
    expect(crcX25(LOGIN.subarray(2, -4))).toBe(0x8cdd);
    expect(crcX25(LOCATION.subarray(2, -4))).toBe(0x8081);
  });

  it("lit l'IMEI de connexion et prépare l'accusé", () => {
    const result = gt06.decode(LOGIN);
    expect(result.messages).toEqual([{ kind: 'login', identifier: '123456789012345' }]);
    expect(result.replies).toEqual([hex('78 78 05 01 00 01 D9 DC 0D 0A')]);
    expect(result.consumed).toBe(LOGIN.length);
  });

  it('lit une position (exemple du constructeur)', () => {
    const [message] = gt06.decode(LOCATION).messages;
    expect(message?.kind).toBe('fix');
    if (message?.kind !== 'fix') return;
    expect(message.fix.recordedAt.toISOString()).toBe('2011-08-29T17:46:16.000Z');
    expect(message.fix.lat).toBeCloseTo(23.11167, 4);
    expect(message.fix.lng).toBeCloseTo(114.40928, 4);
    expect(message.fix.heading).toBe(143);
    expect(message.fix.valid).toBe(true);
  });

  it("place l'ouest et le sud (Sénégal : longitude négative)", () => {
    const date = new Date('2026-12-21T10:00:00Z');
    const [message] = gt06.decode(gt06Location(date, 14.6937, -17.4441, 12, 270)).messages;
    if (message?.kind !== 'fix') throw new Error('position attendue');
    expect(message.fix.lat).toBeCloseTo(14.6937, 4);
    expect(message.fix.lng).toBeCloseTo(-17.4441, 4);
    expect(message.fix.speedKmh).toBe(12);
  });

  it('attend la suite d’une trame coupée et saute les octets parasites', () => {
    const date = new Date('2026-12-21T10:00:00Z');
    const data = Buffer.concat([hex('00 FF'), LOGIN, gt06Location(date, 14.7, -17.4, 0, 0)]);
    const first = gt06.decode(data.subarray(0, 30));
    expect(first.messages).toHaveLength(1);
    expect(first.consumed).toBe(2 + LOGIN.length);
    const second = gt06.decode(data.subarray(first.consumed));
    expect(second.messages[0]?.kind).toBe('fix');
  });

  it('ignore une trame dont le CRC est faux', () => {
    const bad = Buffer.from(LOGIN);
    bad[5] = 0x99;
    expect(gt06.decode(bad).messages).toHaveLength(0);
  });

  it('acquitte le battement de cœur et lit le niveau de batterie', () => {
    const result = gt06.decode(frame(0x13, Buffer.from([0x45, 0x04, 0x04, 0x00, 0x01]), 7));
    expect(result.messages).toEqual([{ kind: 'status', battery: 50 }]);
    expect(result.replies).toEqual([gt06Reply(0x13, 7)]);
  });
});
