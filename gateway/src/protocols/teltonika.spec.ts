import { crc16Ibm } from './crc';
import { teltonikaImei, teltonikaPacket } from '../testing/frames';
import { teltonikaCodec } from './teltonika';

const hex = (s: string) => Buffer.from(s, 'hex');

/** Exemple « Codec 8 » de la documentation Teltonika. */
const CODEC8 = hex(
  '000000000000003608010000016B40D8EA30010000000000000000000000000000000105021503010101425E0F01F10000601A014E0000000000000000010000C7CF',
);

/** Paquet Codec 8 d'une position avec le niveau de batterie (E/S 113). */
describe('Teltonika', () => {
  it("vérifie le CRC de l'exemple du constructeur", () => {
    expect(crc16Ibm(CODEC8.subarray(8, -4))).toBe(0xc7cf);
  });

  it("accepte l'IMEI puis lit l'exemple Codec 8", () => {
    const codec = teltonikaCodec();
    const login = codec.decode(teltonikaImei('356307042441013'));
    expect(login.messages).toEqual([
      { kind: 'login', identifier: '356307042441013', accept: hex('01'), reject: hex('00') },
    ]);
    const result = codec.decode(CODEC8);
    expect(result.consumed).toBe(CODEC8.length);
    expect(result.replies).toEqual([hex('00000001')]);
    const [message] = result.messages;
    if (message?.kind !== 'fix') throw new Error('position attendue');
    expect(message.fix.recordedAt.toISOString()).toBe('2019-06-10T10:04:46.000Z');
    expect(message.fix.valid).toBe(false); // Aucun satellite dans l'exemple.
  });

  it('lit la position et la batterie, même reçues en deux morceaux', () => {
    const codec = teltonikaCodec();
    codec.decode(teltonikaImei('356307042441013'));
    const packet = teltonikaPacket(new Date('2026-12-21T09:30:00Z'), 15.1, -16.25, 35, 64);
    expect(codec.decode(packet.subarray(0, 20)).consumed).toBe(0);
    const [message] = codec.decode(packet).messages;
    if (message?.kind !== 'fix') throw new Error('position attendue');
    expect(message.fix).toMatchObject({ lat: 15.1, lng: -16.25, speedKmh: 35, heading: 90, valid: true, battery: 64 });
  });

  it("n'acquitte pas un paquet abîmé (le boîtier le renverra)", () => {
    const codec = teltonikaCodec();
    codec.decode(teltonikaImei('356307042441013'));
    const bad = Buffer.from(CODEC8);
    bad[20] = bad[20]! ^ 0xff;
    const result = codec.decode(bad);
    expect(result.messages).toHaveLength(0);
    expect(result.replies).toHaveLength(0);
  });
});
