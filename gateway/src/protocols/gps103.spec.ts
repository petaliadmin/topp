import { gps103 } from './gps103';

describe('GPS103 (Coban TK103)', () => {
  it('répond LOAD à la connexion et ON au battement de cœur', () => {
    const result = gps103.decode(Buffer.from('##,imei:359586015829802,A;359586015829802;'));
    expect(result.messages).toEqual([
      { kind: 'login', identifier: '359586015829802' },
      { kind: 'status', identifier: '359586015829802' },
    ]);
    expect(result.replies.map(String)).toEqual(['LOAD', 'ON']);
  });

  it('lit une position (date du boîtier, heure GPS en UTC)', () => {
    const text = 'imei:359586015829802,tracker,261221143000,,F,142955.000,A,1447.4600,N,01726.6460,W,10.00,182;';
    const result = gps103.decode(Buffer.from(text));
    expect(result.consumed).toBe(text.length);
    const [message] = result.messages;
    if (message?.kind !== 'fix') throw new Error('position attendue');
    expect(message.identifier).toBe('359586015829802');
    expect(message.fix.recordedAt.toISOString()).toBe('2026-12-21T14:29:55.000Z');
    expect(message.fix.lat).toBeCloseTo(14.791, 3);
    expect(message.fix.lng).toBeCloseTo(-17.4441, 3);
    expect(message.fix.speedKmh).toBeCloseTo(18.52, 2);
    expect(message.fix).toMatchObject({ heading: 182, valid: true });
  });

  it('marque non établie une position par antennes et garde une trame coupée', () => {
    const text = 'imei:359586015829802,tracker,2612211430,,L,,V,,,,,,;';
    expect(gps103.decode(Buffer.from(text)).messages).toHaveLength(0);
    const partial = gps103.decode(Buffer.from('imei:359586015829802,tracker,26'));
    expect(partial.consumed).toBe(0);
    const lbs = 'imei:359586015829802,tracker,2612211430,,L,142955.000,V,1447.4600,N,01726.6460,W,0,0;';
    const [message] = gps103.decode(Buffer.from(lbs)).messages;
    expect(message?.kind === 'fix' && message.fix.valid).toBe(false);
  });
});
