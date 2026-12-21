import { jt808Frame, jt808Location } from '../testing/frames';
import { jt808Codec } from './jt808';

/** Fabrique une trame JT/T 808 (format 2013) avec échappement. */
describe('JT/T 808', () => {
  it("répond à l'enregistrement et à l'authentification", () => {
    const codec = jt808Codec();
    const register = codec.decode(jt808Frame(0x0100, '13912345678', 1, Buffer.alloc(37)));
    expect(register.messages).toEqual([{ kind: 'login', identifier: '13912345678' }]);
    const reply = register.replies[0]!;
    expect(reply.readUInt16BE(1)).toBe(0x8100);
    const auth = codec.decode(jt808Frame(0x0102, '13912345678', 2, Buffer.from('topp')));
    expect(auth.replies[0]!.readUInt16BE(1)).toBe(0x8001);
  });

  it("lit une position (heure de Pékin ramenée en UTC) et l'acquitte", () => {
    const codec = jt808Codec();
    const date = new Date('2026-12-21T23:30:00Z'); // Déjà le 22 à Pékin.
    const result = codec.decode(jt808Frame(0x0200, '13912345678', 3, jt808Location(date, 14.6937, -17.4441, 42.5, 315)));
    const [message] = result.messages;
    if (message?.kind !== 'fix') throw new Error('position attendue');
    expect(message.identifier).toBe('13912345678');
    expect(message.fix.recordedAt.toISOString()).toBe(date.toISOString());
    expect(message.fix).toMatchObject({ lat: 14.6937, lng: -17.4441, speedKmh: 42.5, heading: 315, valid: true });
    expect(result.replies).toHaveLength(1);
  });

  it('défait l’échappement 7D 02 / 7D 01', () => {
    const codec = jt808Codec();
    // Un numéro de série 0x7E7D oblige à échapper deux octets.
    const data = jt808Frame(0x0002, '13912345678', 0x7e7d, Buffer.alloc(0));
    expect(data.subarray(1, -1).includes(0x7e)).toBe(false);
    const result = codec.decode(data);
    expect(result.messages).toEqual([{ kind: 'login', identifier: '13912345678' }]);
    const ack = result.replies[0]!;
    // Corps de l'accusé : numéro de série de la demande, sans échappement.
    expect(ack.includes(Buffer.from([0x7d, 0x02, 0x7d, 0x01]))).toBe(true);
  });

  it('rejette une trame dont le contrôle est faux et garde une trame coupée', () => {
    const codec = jt808Codec();
    const data = jt808Frame(0x0002, '13912345678', 5, Buffer.alloc(0));
    const bad = Buffer.from(data);
    bad[bad.length - 2] = bad[bad.length - 2]! ^ 0x01;
    expect(codec.decode(bad).messages).toHaveLength(0);
    expect(codec.decode(data.subarray(0, 8)).consumed).toBe(0);
  });
});
